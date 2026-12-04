using ApplicationInterface.Common;
using ApplicationInterface.GenerateFile;
using ApplicationInterface.OnlinePayment;
using ApplicationInterface.PaymentGateway;
using Dapper;
using DomainModel.OnlinePayment;
using DomainModel.PaymentGateway;
using Infrastructure.PaymentGateway;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using System.Data;
using System.Globalization;

namespace Infrastructure.OnlinePayment
{
    public class OptionalFeePaymentService : IOptionalFeePayment
    {
        private const string SchoolKeyTag = "OPFL";
        private const string StudentKeyTag = "OPFS";
        private const int StudentKeyParts = 8;
        private const int SessionMinutes = 30;
        private const int ReturnValidHours = 48;
        private const string DateFormat = "yyyyMMdd";

        private readonly string _connectionString;
        private readonly ISecureKeyService _secureKey;
        private readonly IReportHeaderService _header;
        private readonly IEnumerable<IPaymentGatewayService> _gateways;
        private readonly IPaymentGatewayProvider _gatewayProvider;
        private readonly string? _loginPageUrl;
        private readonly string? _feePageUrl;

        public OptionalFeePaymentService(IConfiguration configuration, ISecureKeyService secureKey, IReportHeaderService header,
            IEnumerable<IPaymentGatewayService> gateways, IPaymentGatewayProvider gatewayProvider)
        {
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString")
                ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
            _secureKey = secureKey;
            _header = header;
            _gateways = gateways;
            _gatewayProvider = gatewayProvider;
            _loginPageUrl = configuration.GetValue<string>("OnlinePayment:OptionalFeeLoginPageUrl")?.Trim().TrimEnd('/');
            _feePageUrl = configuration.GetValue<string>("OnlinePayment:OptionalFeePageUrl")?.Trim().TrimEnd('/');
        }

        private sealed record SchoolKey(string GroupCode, string BranchCode);

        private sealed record StudentKey(string GroupCode, string BranchCode, long SessionId, long StudentId,
            string ControlNo, DateTime DateOfBirth, DateTimeOffset ExpiresAt);

        public Task<OptionalFeeLinkResult?> GetLoginLinkAsync(OptionalFeeLinkRequest request)
        {
            if (string.IsNullOrWhiteSpace(request.GroupCode) || string.IsNullOrWhiteSpace(request.BranchCode)
                || !IsWebUrl(_loginPageUrl))
                return Task.FromResult<OptionalFeeLinkResult?>(null);

            var key = _secureKey.Protect(SchoolKeyTag, request.GroupCode.Trim(), request.BranchCode.Trim());
            return Task.FromResult<OptionalFeeLinkResult?>(new OptionalFeeLinkResult
            {
                Link = $"{_loginPageUrl}?school={Uri.EscapeDataString(key)}"
            });
        }

        public async Task<OptionalFeeSchoolInfo?> GetSchoolAsync(string? schoolKey)
        {
            var school = ReadSchoolKey(schoolKey);
            return school == null ? null : await GetSchoolInfoAsync(school.GroupCode, school.BranchCode);
        }

        public async Task<(int Code, OptionalFeeLoginResult? Result)> LoginAsync(OptionalFeeLoginRequest request)
        {
            var school = ReadSchoolKey(request.SchoolKey);
            if (school == null)
                return (-1, null);
            if (string.IsNullOrWhiteSpace(request.AdmissionNo) || request.DateOfBirth == null)
                return (-2, null);

            var dob = request.DateOfBirth.Value.Date;
            var student = await GetStudentAsync(school.GroupCode, school.BranchCode, request.AdmissionNo.Trim(), dob);
            if (student == null || student.StudentId <= 0 || student.SessionId <= 0)
                return (-2, null);

            var key = _secureKey.Protect(StudentKeyTag, school.GroupCode, school.BranchCode, student.SessionId, student.StudentId,
                student.ControlNo ?? request.AdmissionNo.Trim(), dob.ToString(DateFormat, CultureInfo.InvariantCulture),
                DateTimeOffset.UtcNow.AddMinutes(SessionMinutes).ToUnixTimeSeconds());
            return (1, new OptionalFeeLoginResult { Key = key });
        }

        public async Task<(int Code, OptionalFeeInfo? Info)> GetOptionalFeesAsync(string? key)
        {
            var k = ReadStudentKey(key, allowExpired: false);
            if (k == null)
                return (-1, null);

            var student = await GetKeyStudentAsync(k);
            if (student == null)
                return (-2, null);

            var info = new OptionalFeeInfo
            {
                School = await GetSchoolInfoAsync(k.GroupCode, k.BranchCode),
                Student = ToView(student),
                Heads = (await GetHeadsAsync(k)).ToList(),
                Gateways = await _gatewayProvider.ListForFeeAsync(FeeRequest(k, null))
            };
            return (1, info);
        }

        public async Task<(int Code, OptionalFeeGatewayStart? Start)> StartPaymentAsync(OptionalFeePayRequest request)
        {
            var k = ReadStudentKey(request.Key, allowExpired: false);
            if (k == null)
                return (-1, null);

            var headIds = request.HeadIds.Where(id => id > 0).Distinct().ToList();
            if (headIds.Count == 0)
                return (-3, null);

            if (await GetKeyStudentAsync(k) == null)
                return (-2, null);

            var heads = (await GetHeadsAsync(k)).ToDictionary(h => h.ActGroupFeeHeadID);
            if (headIds.Any(id => heads.TryGetValue(id, out var h) && h.IsFeePaid))
                return (-4, null);
            if (headIds.Any(id => !heads.TryGetValue(id, out var h) || h.IsExpired))
                return (-3, null);

            var found = await _gatewayProvider.FindForFeeAsync(FeeRequest(k, request.Gateway));
            if (found == null)
                return (-5, null);
            if (!IsWebUrl(_feePageUrl))
                return (-99, null);
            var (gateway, settings) = found.Value;

            using var con = new SqlConnection(_connectionString);
            var param = new DynamicParameters();
            param.Add("@GroupCode", k.GroupCode);
            param.Add("@BranchCode", k.BranchCode);
            param.Add("@SessionId", k.SessionId);
            param.Add("@StudentId", k.StudentId);
            param.Add("@DetChallanIds", string.Join(",", headIds));
            param.Add("@PaymentGateway", gateway.GatewayName);
            param.Add("@CreatedBy", k.StudentId.ToString(CultureInfo.InvariantCulture));
            param.Add("@RefNo", dbType: DbType.AnsiString, size: 50, direction: ParameterDirection.Output);
            param.Add("@Amount", dbType: DbType.Decimal, precision: 18, scale: 2, direction: ParameterDirection.Output);
            param.Add("@Result", dbType: DbType.Int32, direction: ParameterDirection.Output);
            await con.ExecuteAsync("USP_Online_InitiateOPTFeeDetails", param, commandType: CommandType.StoredProcedure);

            var code = param.Get<int?>("@Result") ?? -99;
            var refNo = param.Get<string?>("@RefNo");
            var amount = param.Get<decimal?>("@Amount") ?? 0;
            if (code == -1)
                return (-2, null);
            if (code == -2)
                return (-3, null);
            if (code is -3 or -4)
                return (code, null);
            if (code != 1 || string.IsNullOrWhiteSpace(refNo) || refNo == "0" || amount <= 0)
                return (-99, null);

            var returnKey = _secureKey.Protect(StudentKeyTag, k.GroupCode, k.BranchCode, k.SessionId, k.StudentId, k.ControlNo,
                k.DateOfBirth.ToString(DateFormat, CultureInfo.InvariantCulture),
                DateTimeOffset.UtcNow.AddMinutes(SessionMinutes).ToUnixTimeSeconds());
            var returnUrl = $"{_feePageUrl}?key={Uri.EscapeDataString(returnKey)}&order={Uri.EscapeDataString(refNo)}";

            var order = await gateway.CreateOrderAsync(settings, refNo, amount, returnUrl);
            if (!order.Success)
            {
                await MarkFailedAsync(refNo);
                return (-6, null);
            }
            return (1, new OptionalFeeGatewayStart { RedirectUrl = order.RedirectUrl });
        }

        public async Task<(int Code, OptionalFeeVerifyResult? Result)> VerifyPaymentAsync(OptionalFeeVerifyRequest request)
        {
            var k = ReadStudentKey(request.Key, allowExpired: true);
            if (k == null || string.IsNullOrWhiteSpace(request.OrderId))
                return (-1, null);

            var order = await GetOrderAsync(request.OrderId.Trim(), null);
            if (order == null || order.StudentId != k.StudentId || order.SessionId != k.SessionId
                || !string.Equals(order.GroupCode, k.GroupCode, StringComparison.OrdinalIgnoreCase)
                || !string.Equals(order.BranchCode, k.BranchCode, StringComparison.OrdinalIgnoreCase))
                return (-1, null);

            if (order.Status == 1)
                return (1, new OptionalFeeVerifyResult { Status = "PAID", Receipt = await GetReceiptAsync(k, order.RefNo) });

            var found = await _gatewayProvider.FindByNameAsync(order.PaymentGateway, k.GroupCode, k.BranchCode);
            if (found == null)
                return (-5, null);
            var (gateway, settings) = found.Value;

            var status = await gateway.GetOrderStatusAsync(settings, order.RefNo);
            if (status == null)
                return (-6, null);

            if (status.IsCompleted)
            {
                if (!await CompleteOrderAsync(order, status, gateway.GatewayName))
                    return (-6, null);
                return (1, new OptionalFeeVerifyResult { Status = "PAID", Receipt = await GetReceiptAsync(k, order.RefNo) });
            }

            if (status.IsFailed)
            {
                await MarkFailedAsync(order.RefNo);
                return (1, new OptionalFeeVerifyResult { Status = "FAILED" });
            }

            return (1, new OptionalFeeVerifyResult { Status = "PENDING" });
        }

        public async Task<bool> HandleGatewayWebhookAsync(string gatewayName, string? authorization, string body)
        {
            var gateway = _gateways.FindByName(gatewayName);
            if (gateway == null)
                return false;

            var refNo = gateway.ReadWebhookOrderId(body);
            if (string.IsNullOrWhiteSpace(refNo) || refNo.Length > 50)
                return false;

            var order = await GetOrderAsync(refNo, gateway.GatewayName);
            if (order == null)
                return false;

            var settings = await gateway.GetSettingsAsync(order.GroupCode, order.BranchCode);
            if (settings == null || !gateway.IsValidWebhook(settings, authorization, body))
                return false;

            if (order.Status == 1)
                return true;

            var status = await gateway.GetOrderStatusAsync(settings, order.RefNo);
            if (status?.IsCompleted == true)
                await CompleteOrderAsync(order, status, gateway.GatewayName);
            else if (status?.IsFailed == true)
                await MarkFailedAsync(order.RefNo);
            return true;
        }

        private static PaymentGatewayFeeRequest FeeRequest(StudentKey k, string? gateway) => new()
        {
            GroupCode = k.GroupCode,
            BranchCode = k.BranchCode,
            FeeType = PaymentFeeType.OptionalFee,
            SessionId = k.SessionId,
            StudentId = k.StudentId,
            Gateway = gateway
        };

        private SchoolKey? ReadSchoolKey(string? key)
        {
            var parts = _secureKey.Unprotect(key, 3);
            if (parts == null || parts[0] != SchoolKeyTag || parts[1].Length == 0 || parts[2].Length == 0)
                return null;
            return new SchoolKey(parts[1], parts[2]);
        }

        private StudentKey? ReadStudentKey(string? key, bool allowExpired)
        {
            var parts = _secureKey.Unprotect(key, StudentKeyParts);
            if (parts == null || parts[0] != StudentKeyTag || parts[1].Length == 0 || parts[2].Length == 0
                || !long.TryParse(parts[3], NumberStyles.None, CultureInfo.InvariantCulture, out var sessionId) || sessionId <= 0
                || !long.TryParse(parts[4], NumberStyles.None, CultureInfo.InvariantCulture, out var studentId) || studentId <= 0
                || parts[5].Length == 0
                || !DateTime.TryParseExact(parts[6], DateFormat, CultureInfo.InvariantCulture, DateTimeStyles.None, out var dob)
                || !long.TryParse(parts[7], NumberStyles.None, CultureInfo.InvariantCulture, out var expires))
                return null;

            var expiresAt = DateTimeOffset.FromUnixTimeSeconds(expires);
            var limit = allowExpired ? expiresAt.AddHours(ReturnValidHours) : expiresAt;
            if (limit < DateTimeOffset.UtcNow)
                return null;

            return new StudentKey(parts[1], parts[2], sessionId, studentId, parts[5], dob, expiresAt);
        }

        private async Task<OnlinePaymentStudent?> GetStudentAsync(string groupCode, string branchCode, string controlNo, DateTime dateOfBirth)
        {
            using var con = new SqlConnection(_connectionString);
            return await con.QueryFirstOrDefaultAsync<OnlinePaymentStudent>("V3M_FIN_GetStudentDetailsForOnlinePayment",
                new { GroupCode = groupCode, BranchCode = branchCode, ControlNo = controlNo, DateOfBirth = dateOfBirth.Date },
                commandType: CommandType.StoredProcedure);
        }

        private async Task<OnlinePaymentStudent?> GetKeyStudentAsync(StudentKey k)
        {
            var student = await GetStudentAsync(k.GroupCode, k.BranchCode, k.ControlNo, k.DateOfBirth);
            return student != null && student.StudentId == k.StudentId && student.SessionId == k.SessionId ? student : null;
        }

        private async Task<IEnumerable<OptionalFeeHead>> GetHeadsAsync(StudentKey k)
        {
            using var con = new SqlConnection(_connectionString);
            return await con.QueryAsync<OptionalFeeHead>("V3M_FIN_UspGetOPTFeeHeadDetailForOnlinePayment",
                new { k.GroupCode, k.BranchCode, k.SessionId, k.StudentId },
                commandType: CommandType.StoredProcedure);
        }

        private async Task<OptionalFeeOnlineOrder?> GetOrderAsync(string refNo, string? gatewayName)
        {
            using var con = new SqlConnection(_connectionString);
            return await con.QueryFirstOrDefaultAsync<OptionalFeeOnlineOrder>("V3M_FIN_GetOptionalFeeOnlineOrder",
                new { RefNo = refNo, PaymentGateway = gatewayName ?? "" },
                commandType: CommandType.StoredProcedure);
        }

        private async Task<bool> CompleteOrderAsync(OptionalFeeOnlineOrder order, PaymentOrderStatus status, string gatewayName)
        {
            if (!status.IsAmountMatched(order.Amount))
                return false;

            using var con = new SqlConnection(_connectionString);
            var param = new DynamicParameters();
            param.Add("@RefNo", order.RefNo);
            param.Add("@TransId", Truncate(status.TransactionId ?? order.RefNo, 200));
            param.Add("@ModeOfPayment", Truncate(status.PaymentMode ?? gatewayName, 20));
            param.Add("@Result", dbType: DbType.Int32, direction: ParameterDirection.Output);
            await con.ExecuteAsync("V3M_FIN_CompleteOptionalFeePayment", param, commandType: CommandType.StoredProcedure);

            var code = param.Get<int?>("@Result") ?? -99;
            return code is 1 or -2;
        }

        private async Task MarkFailedAsync(string refNo)
        {
            using var con = new SqlConnection(_connectionString);
            await con.ExecuteAsync("V3M_FIN_FailOptionalFeePayment", new { RefNo = refNo }, commandType: CommandType.StoredProcedure);
        }

        private async Task<OptionalFeeReceipt?> GetReceiptAsync(StudentKey k, string refNo)
        {
            OptionalFeeReceipt? receipt;
            using (var con = new SqlConnection(_connectionString))
            {
                using var multi = await con.QueryMultipleAsync("V3M_FIN_GetOptionalFeePaymentReceipt",
                    new { RefNo = refNo }, commandType: CommandType.StoredProcedure);
                receipt = await multi.ReadFirstOrDefaultAsync<OptionalFeeReceipt>();
                if (receipt == null)
                    return null;
                receipt.Items = (await multi.ReadAsync<OptionalFeeReceiptItem>()).ToList();
            }

            var student = await GetKeyStudentAsync(k);
            receipt.SchoolName = (await GetSchoolInfoAsync(k.GroupCode, k.BranchCode)).SchoolName;
            receipt.StudentName = student?.StudentName;
            receipt.AdmissionNo = student?.ControlNo ?? k.ControlNo;
            receipt.ClassSection = student?.ClassSection;
            return receipt;
        }

        private async Task<OptionalFeeSchoolInfo> GetSchoolInfoAsync(string groupCode, string branchCode)
        {
            var header = await _header.GetReportHeaderAsync(groupCode, branchCode);
            return new OptionalFeeSchoolInfo
            {
                SchoolName = string.IsNullOrWhiteSpace(header.SchoolName) ? "V3M International School" : header.SchoolName.Trim(),
                Address = header.Address?.Trim(),
                Phone = header.Phone?.Trim(),
                Email = header.Email?.Trim()
            };
        }

        private static OptionalFeeStudent ToView(OnlinePaymentStudent s) => new()
        {
            AdmissionNo = s.ControlNo,
            StudentName = s.StudentName,
            FatherName = s.FatherName,
            Email = s.FatherEMail,
            ContactNo = s.FatherContactNo,
            ClassSection = s.ClassSection,
            SessionName = s.SessionName
        };

        private static bool IsWebUrl(string? url) =>
            Uri.TryCreate(url, UriKind.Absolute, out var uri) && (uri.Scheme == Uri.UriSchemeHttps || uri.Scheme == Uri.UriSchemeHttp);

        private static string Truncate(string value, int max) => value.Length <= max ? value : value[..max];
    }
}
