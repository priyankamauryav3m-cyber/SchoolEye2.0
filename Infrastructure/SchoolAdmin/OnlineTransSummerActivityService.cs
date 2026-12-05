using ApplicationInterface.PaymentGateway;
using ApplicationInterface.SchoolAdmin;
using Dapper;
using DomainModel.PaymentGateway;
using DomainModel.SchoolAdmin;
using Infrastructure.PaymentGateway;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using System;
using System.Collections.Generic;
using System.Data;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;

namespace Infrastructure.SchoolAdmin
{
    public class OnlineTransSummerActivityService : IOnlineTransSummerActivity
    {
        private const string VerifyType = "dbo.FIN_SummerActivityVerifyType";
        private const int SaveSuccessful = 1;
        private const int SaveFailed = 2;
        private const string SettlementFailed = "FAILED";
        private const string SettledBy = "system";
        private const int MaxSettleDays = 31;
        private const string PrintAllTransTypes = "0";
        private const string PrintCallFor = "Print";
        private static readonly DateTime PrintMinDate = new(2000, 1, 1);

        private readonly string _connectionString;
        private readonly IEnumerable<IPaymentGatewayService> _gateways;
        private readonly ILogger<OnlineTransSummerActivityService> _logger;

        public OnlineTransSummerActivityService(IConfiguration configuration, IEnumerable<IPaymentGatewayService> gateways,
            ILogger<OnlineTransSummerActivityService> logger)
        {
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString")
                ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
            _gateways = gateways;
            _logger = logger;
        }

        public async Task<IEnumerable<string>> GetPaymentGatewaysAsync(PaymentGatewaySearch search)
        {
            using var con = new SqlConnection(_connectionString);
            var param = new DynamicParameters();
            param.Add("@GroupCode", search.GroupCode, DbType.AnsiString, size: 10);
            param.Add("@BranchCode", search.BranchCode, DbType.AnsiString, size: 10);
            return await con.QueryAsync<string>("V3M_FIN_GetPaymentGatewayList", param,
                commandType: CommandType.StoredProcedure, commandTimeout: 120);
        }

        public async Task<IEnumerable<OnlineTransSummerActivityRow>> SearchAsync(OnlineTransSummerActivitySearch search)
        {
            using var con = new SqlConnection(_connectionString);
            var param = new DynamicParameters();
            param.Add("@GroupCode", search.GroupCode, DbType.AnsiString, size: 10);
            param.Add("@BranchCode", search.BranchCode, DbType.AnsiString, size: 10);
            param.Add("@SessionId", search.SessionId, DbType.Int64);
            param.Add("@PaymentGateway", search.PaymentGateway?.Trim() ?? "", DbType.AnsiString, size: 50);
            param.Add("@OrderId", search.OrderId?.Trim() ?? "", DbType.AnsiString, size: 100);
            param.Add("@TransStatus", search.TransStatus, DbType.Int32);
            param.Add("@TransFromDate", search.TransFromDate?.Date, DbType.Date);
            param.Add("@TransToDate", search.TransToDate?.Date, DbType.Date);
            param.Add("@TransType", OnlineTransSummerActivityRow.SummerActivityFeeType, DbType.AnsiString, size: 30);
            return await con.QueryAsync<OnlineTransSummerActivityRow>("V3M_FIN_GetOnlineTransForSummerActivity", param,
                commandType: CommandType.StoredProcedure, commandTimeout: 120);
        }

        public async Task<List<OnlineTransPrintRow>> GetPrintAsync(OnlineTransSummerActivitySearch search)
        {
            var gateways = string.IsNullOrWhiteSpace(search.PaymentGateway)
                ? (await GetPaymentGatewaysAsync(new PaymentGatewaySearch { GroupCode = search.GroupCode, BranchCode = search.BranchCode }))
                    .Where(x => !string.IsNullOrWhiteSpace(x)).Select(x => x.Trim()).Distinct(StringComparer.OrdinalIgnoreCase).ToList()
                : new List<string> { search.PaymentGateway.Trim() };

            var hasDates = search.TransFromDate.HasValue || search.TransToDate.HasValue;
            var rows = new List<OnlineTransPrintRow>();
            using var con = new SqlConnection(_connectionString);
            foreach (var gateway in gateways)
            {
                var param = new DynamicParameters();
                param.Add("@GroupCode", search.GroupCode, DbType.AnsiString, size: 20);
                param.Add("@BranchCode", search.BranchCode, DbType.AnsiString, size: 20);
                param.Add("@SessionId", search.SessionId, DbType.Int64);
                param.Add("@TransType", PrintAllTransTypes, DbType.AnsiString, size: 30);
                param.Add("@IsDateApp", hasDates ? 1 : 0, DbType.Int32);
                param.Add("@TransFromDate", (search.TransFromDate ?? PrintMinDate).Date, DbType.Date);
                param.Add("@TransToDate", (search.TransToDate ?? DateTime.Today).Date, DbType.Date);
                param.Add("@TransStatus", search.TransStatus.ToString(), DbType.AnsiString, size: 5);
                param.Add("@FirstName", "", DbType.AnsiString, size: 30);
                param.Add("@ControlNo", "", DbType.AnsiString, size: 30);
                param.Add("@OrderId", search.OrderId?.Trim() ?? "", DbType.AnsiString, size: 50);
                param.Add("@CallFor", PrintCallFor, DbType.AnsiString, size: 20);
                param.Add("@PaymentGateWay", gateway, DbType.AnsiString, size: 20);
                param.Add("@StudentId", 0L, DbType.Int64);

                var data = await con.QueryAsync("V3M_FIN_GetOnlineTrans", param, commandType: CommandType.StoredProcedure, commandTimeout: 120);
                foreach (IDictionary<string, object?> r in data)
                {
                    rows.Add(new OnlineTransPrintRow
                    {
                        TransId = Text(r, "Trans. Id"),
                        StudentNo = Text(r, "Student No."),
                        StudentName = Text(r, "Student Name"),
                        Amount = r.TryGetValue("Amount", out var amount) && amount != null ? Convert.ToDecimal(amount) : null,
                        TransDate = Text(r, "Trans Date"),
                        FeeType = Text(r, "Fee Type"),
                        Status = Text(r, "Status"),
                        IsSettled = Text(r, "IsSettled")
                    });
                }
            }
            return rows;
        }

        private static string? Text(IDictionary<string, object?> row, string column) =>
            row.TryGetValue(column, out var value) && value != null ? value.ToString()?.Trim() : null;

        public async Task<OnlineTransVerifyResult> VerifyAsync(OnlineTransVerifyRequest request, CancellationToken ct = default)
        {
            var refNos = request.RefNos
                .Where(x => !string.IsNullOrWhiteSpace(x))
                .Select(x => x.Trim())
                .Distinct(StringComparer.OrdinalIgnoreCase)
                .Take(OnlineTransVerifyRequest.MaxRefNos)
                .ToList();

            var result = new OnlineTransVerifyResult();

            var found = await _gateways.FindForBranchAsync(request.GroupCode!, request.BranchCode!);
            if (found == null)
            {
                result.Rows.AddRange(refNos.Select(x => new OnlineTransVerifyRow
                {
                    RefNo = x,
                    Message = "Payment gateway is not configured for verify in this branch."
                }));
                return result;
            }
            var (gateway, settings) = found.Value;

            foreach (var refNo in refNos)
            {
                var row = new OnlineTransVerifyRow { RefNo = refNo };
                result.Rows.Add(row);

                var order = await GetOrderAsync(refNo);
                if (order == null
                    || !string.Equals(order.GroupCode?.Trim(), request.GroupCode!.Trim(), StringComparison.OrdinalIgnoreCase)
                    || !string.Equals(order.BranchCode?.Trim(), request.BranchCode!.Trim(), StringComparison.OrdinalIgnoreCase))
                {
                    row.Message = "Transaction not found.";
                    continue;
                }

                PaymentOrderStatus? status;
                try
                {
                    status = await gateway.GetOrderStatusAsync(settings, order.RefNo, ct);
                }
                catch (Exception ex) when (ex is not OperationCanceledException)
                {
                    _logger.LogError(ex, "Summer activity verify failed for {RefNo}", order.RefNo);
                    status = null;
                }

                if (status == null)
                {
                    row.Message = "Gateway did not respond. Please try again.";
                    continue;
                }

                if (status.IsCompleted)
                {
                    if (!status.IsAmountMatched(order.Amount))
                    {
                        row.Message = "Amount mismatch with the gateway.";
                        continue;
                    }
                    row.SaveStatus = SaveSuccessful;
                    row.TransId = Truncate(status.TransactionId ?? order.RefNo, 200);
                    row.ModeOfPayment = Truncate(status.PaymentMode ?? gateway.GatewayName, 20);
                    row.UTRNo = Truncate(status.Utr ?? "", 50);
                    row.Result = OnlineTransVerifyRow.Successful;
                    row.Message = "Payment received.";
                }
                else if (status.IsFailed)
                {
                    row.SaveStatus = SaveFailed;
                    row.Result = OnlineTransVerifyRow.Failed;
                    row.Message = "Payment failed at the gateway.";
                }
                else
                {
                    row.Result = OnlineTransVerifyRow.Pending;
                    row.Message = "Payment is still pending at the gateway.";
                }
            }

            var toSave = result.Rows.Where(x => x.SaveStatus is SaveSuccessful or SaveFailed).ToList();
            if (toSave.Count > 0)
            {
                var changed = await SaveResultsAsync(request.GroupCode!, request.BranchCode!, gateway.GatewayName, toSave);
                if (changed == null)
                    throw new InvalidOperationException("Verify result could not be saved.");

                foreach (var row in toSave.Where(x => !changed.Contains(x.RefNo!)))
                {
                    row.Result = OnlineTransVerifyRow.Skipped;
                    row.Message = "No change: already successful or paid through another gateway.";
                }
            }

            return result;
        }

        public async Task<OnlineTransSettleResult> SettleAsync(PaymentGatewaySearch request, CancellationToken ct = default)
        {
            var groupCode = request.GroupCode!.Trim();
            var branchCode = request.BranchCode!.Trim();
            var result = new OnlineTransSettleResult();

            foreach (var gateway in _gateways.Where(g => g.CanSettle))
            {
                var settings = await gateway.GetSettingsAsync(groupCode, branchCode);
                if (settings == null)
                    continue;

                var row = new OnlineTransSettleRow { Gateway = gateway.DisplayName };
                result.Rows.Add(row);

                if (!settings.IsSettlementProcess)
                {
                    row.Message = "Settlement is not enabled for this gateway.";
                    continue;
                }

                var dates = (await GetDatesToSettleAsync(groupCode, branchCode, gateway.GatewayName)).Take(MaxSettleDays).ToList();
                if (dates.Count == 0)
                {
                    row.Success = true;
                    row.Message = "Already settled up to yesterday.";
                    continue;
                }

                foreach (var date in dates)
                {
                    PaymentSettlementResult settlements;
                    try
                    {
                        settlements = await gateway.GetSettlementsAsync(settings, date, ct);
                    }
                    catch (Exception ex) when (ex is not OperationCanceledException)
                    {
                        _logger.LogError(ex, "Settlement fetch failed for {Gateway} {Date:yyyy-MM-dd}", gateway.GatewayName, date);
                        settlements = PaymentSettlementResult.Fail("Gateway did not respond. Please try again.");
                    }

                    if (!settlements.Success)
                    {
                        row.Message = $"{date:dd-MM-yyyy}: {settlements.Error}";
                        break;
                    }

                    var saved = await SaveSettlementsAsync(groupCode, branchCode, gateway.GatewayName, settings.PGID, SettledBy, date, settlements.Items);
                    if (saved < 0)
                        throw new InvalidOperationException("Settlement could not be saved.");

                    row.DaysSettled++;
                    row.SettlementsSaved += saved;
                }

                if (row.Message == null)
                {
                    row.Success = true;
                    row.Message = $"Settled up to {dates[^1]:dd-MM-yyyy}.";
                }
            }

            return result;
        }

        private async Task<List<DateTime>> GetDatesToSettleAsync(string groupCode, string branchCode, string gatewayName)
        {
            using var con = new SqlConnection(_connectionString);
            var param = new DynamicParameters();
            param.Add("@GroupCode", groupCode, DbType.AnsiString, size: 10);
            param.Add("@BranchCode", branchCode, DbType.AnsiString, size: 10);
            param.Add("@Gateway", gatewayName, DbType.AnsiString, size: 20);
            return (await con.QueryAsync<DateTime>("V3M_FIN_ONLINE_GetAllDaysBetweenTwoDate", param,
                commandType: CommandType.StoredProcedure, commandTimeout: 120)).ToList();
        }

        private async Task<int> SaveSettlementsAsync(string groupCode, string branchCode, string gatewayName, int societyId, string createdBy,
            DateTime date, List<PaymentSettlement> settlements)
        {
            var utrNos = settlements
                .Where(s => !string.IsNullOrWhiteSpace(s.Utr) && !string.Equals(s.State, SettlementFailed, StringComparison.OrdinalIgnoreCase))
                .Select(s => Truncate(s.Utr!.Trim().Replace(",", ""), 50))
                .Distinct(StringComparer.OrdinalIgnoreCase);
            var refNos = settlements
                .Where(s => !string.IsNullOrWhiteSpace(s.OrderId) && !string.IsNullOrWhiteSpace(s.Utr))
                .Select(s => Truncate(s.OrderId!.Trim().Replace(",", ""), 100))
                .Distinct(StringComparer.OrdinalIgnoreCase);

            using var con = new SqlConnection(_connectionString);
            var param = new DynamicParameters();
            param.Add("@GroupCode", groupCode, DbType.AnsiString, size: 10);
            param.Add("@BranchCode", branchCode, DbType.AnsiString, size: 10);
            param.Add("@Gateway", gatewayName, DbType.AnsiString, size: 20);
            param.Add("@SocietyId", societyId, DbType.Int32);
            param.Add("@SettelementDate", date.Date, DbType.Date);
            param.Add("@UTRNos", string.Join(",", utrNos), DbType.AnsiString, size: -1);
            param.Add("@RefNos", string.Join(",", refNos), DbType.String, size: -1);
            param.Add("@CreatedBy", Truncate(createdBy, 50), DbType.AnsiString, size: 50);
            param.Add("@Saved", dbType: DbType.Int32, direction: ParameterDirection.Output);
            await con.ExecuteAsync("V3M_FIN_ONLINE_SaveTransSettlement", param,
                commandType: CommandType.StoredProcedure, commandTimeout: 120);
            return param.Get<int?>("@Saved") ?? -99;
        }

        private async Task<OnlineTransVerifyOrder?> GetOrderAsync(string refNo)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@ReferenceNo", refNo, DbType.String, size: 50);
                param.Add("@TransType", OnlineTransVerifyOrder.SummerActivityTransType, DbType.AnsiString, size: 50);
                using var reader = await con.ExecuteReaderAsync("GetOnlineSummerActivityDetailsByRefNo", param,
                    commandType: CommandType.StoredProcedure, commandTimeout: 120);
                if (!await reader.ReadAsync())
                    return null;

                return new OnlineTransVerifyOrder
                {
                    RefNo = refNo,
                    GroupCode = Convert.ToString(reader[reader.GetOrdinal("GroupCode")]) ?? "",
                    BranchCode = Convert.ToString(reader[reader.GetOrdinal("BranchCode")]) ?? "",
                    SessionId = reader[reader.GetOrdinal("SessionId")] is DBNull ? 0 : Convert.ToInt64(reader[reader.GetOrdinal("SessionId")]),
                    StudentId = reader[reader.GetOrdinal("StudentId")] is DBNull ? 0 : Convert.ToInt32(reader[reader.GetOrdinal("StudentId")]),
                    Amount = reader[reader.GetOrdinal("Amount")] is DBNull ? 0 : Convert.ToDecimal(reader[reader.GetOrdinal("Amount")])
                };
            }
            catch (Exception)
            {

                throw;
            }
        }

        // returns the RefNos that were actually changed, null when the save failed
        private async Task<HashSet<string>?> SaveResultsAsync(string groupCode, string branchCode, string gatewayName, List<OnlineTransVerifyRow> rows)
        {
            try
            {
                var table = NewVerifyTable();
                foreach (var r in rows)
                    table.Rows.Add(r.RefNo, r.SaveStatus, (object?)r.TransId ?? DBNull.Value,
                        (object?)r.ModeOfPayment ?? DBNull.Value, (object?)r.UTRNo ?? DBNull.Value);

                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", groupCode, DbType.AnsiString, size: 10);
                param.Add("@BranchCode", branchCode, DbType.AnsiString, size: 10);
                param.Add("@PaymentGateway", gatewayName, DbType.AnsiString, size: 50);
                param.Add("@Results", table.AsTableValuedParameter(VerifyType));
                param.Add("@Updated", dbType: DbType.Int32, direction: ParameterDirection.Output);
                var changed = (await con.QueryAsync<string>("V3M_FIN_SaveSummerActivityVerifyResult", param,
                    commandType: CommandType.StoredProcedure, commandTimeout: 120)).ToList();

                if ((param.Get<int?>("@Updated") ?? -99) < 0)
                    return null;
                return new HashSet<string>(changed, StringComparer.OrdinalIgnoreCase);
            }
            catch (Exception)
            {

                throw;
            }
        }

        private static DataTable NewVerifyTable()
        {
            var table = new DataTable();
            table.Columns.Add("RefNo", typeof(string));
            table.Columns.Add("Status", typeof(int));
            table.Columns.Add("TransId", typeof(string));
            table.Columns.Add("ModeOfPayment", typeof(string));
            table.Columns.Add("UTRNo", typeof(string));
            return table;
        }

        private static string Truncate(string value, int max) => value.Length <= max ? value : value[..max];
    }
}
