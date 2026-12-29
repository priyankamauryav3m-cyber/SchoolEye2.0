using ApplicationInterface.FinanceMNGT.FeeMNGT;
using Dapper;
using DomainModel.FinanceMNGT;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using System.Data;

namespace Infrastructure.FinanceMNGT.FeeMNGT
{
    public class StudentFeeService:IStudentFeeRepository
    {
        private readonly string _connectionString;

        public StudentFeeService(IConfiguration configuration)
        {
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString")    ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
        }

        public async Task<AdjustStudentFeeHeadWiseResponse> AdjustStudentFeeHeadWise(AdjustStudentFeeHeadWiseRequest request)
        {
            try
            {
                using var connection = new SqlConnection(_connectionString);
                var table = new DataTable();
                table.Columns.Add("FeeHeadId", typeof(int));
                table.Columns.Add("PaidAmount", typeof(decimal));
                table.Columns.Add("LumpsumAmount", typeof(decimal));
                table.Columns.Add("MonthNoCsv", typeof(string));
                table.Columns.Add("FeeHeadAmount", typeof(decimal));
                table.Columns.Add("Concession", typeof(decimal));
                table.Columns.Add("Deduction", typeof(decimal));
                table.Columns.Add("StatusFlag", typeof(string));
                table.Columns.Add("DetInvoiceId", typeof(int));
                table.Columns.Add("AdjustAmount", typeof(decimal));

                foreach (var item in request.FeeHeadDetails)
                {
                    table.Rows.Add(
                        item.FeeHeadId, item.PaidAmount, item.LumpsumAmount, item.MonthNoCsv,
                        item.FeeHeadAmount, item.Concession, item.Deduction, item.StatusFlag,
                        item.DetInvoiceId, item.AdjustAmount);
                }

                var param = new DynamicParameters();
                param.Add("@StudentId", request.StudentId);
                param.Add("@GroupCode", request.GroupCode);
                param.Add("@BranchCode", request.BranchCode);
                param.Add("@SessionId", request.SessionId);
                param.Add("@ClassCode", request.ClassCode);
                param.Add("@SectionId", request.SectionId);
                param.Add("@PaidAmount", request.PaidAmount);
                param.Add("@Balance", request.Balance);
                param.Add("@ReceiptTotalAmount", request.ReceiptTotalAmount);
                param.Add("@PaymentMode", request.PaymentMode);
                param.Add("@ChequeNo", request.ChequeNo);
                param.Add("@ChequeDate", request.ChequeDate);
                param.Add("@ChequeBank", request.ChequeBank);
                param.Add("@ChequeType", request.ChequeType);
                param.Add("@LateFee", request.LateFee);
                param.Add("@PreviousBalance", request.PreviousBalance);
                param.Add("@Remark", request.Remark);
                param.Add("@SocietyId", request.SocietyId);
                param.Add("@CreatedBy", request.CreatedBy);
                param.Add("@ReceiptDate", request.ReceiptDate);
                param.Add("@BankAccountId", request.BankAccountId);
                param.Add("@BankBranch", request.BankBranch);
                param.Add("@RequestKey", request.RequestKey);
                param.Add("@FeeHeadDetails", table.AsTableValuedParameter("dbo.FeeHeadDetailType"));
                param.Add("@StudentReceiptNo", dbType: DbType.String, size: 50, direction: ParameterDirection.Output);
                param.Add("@ReceiptId", dbType: DbType.Int64, direction: ParameterDirection.Output);
                // 0 cash paid (dues taken from advance only) -> the SP makes no receipt
                param.Add("@SkipReceiptWhenNoCash", true);

                await connection.ExecuteAsync("V3M_FIN_InsertCounterReceiptDetails",
                      param,
                      commandType: CommandType.StoredProcedure);

                // SP gives '' and 0 for an adjustment without receipt; NULL means it stopped without saving
                var receiptNo = param.Get<string?>("@StudentReceiptNo");
                var receiptId = param.Get<long?>("@ReceiptId");

                return new AdjustStudentFeeHeadWiseResponse
                {
                    StudentReceiptNo = receiptNo ?? "",
                    ReceiptId = receiptId ?? 0,
                    AdjustedFromAdvanceOnly = receiptNo == "" && receiptId == 0 && request.PaidAmount <= 0
                };
            }
            catch (SqlException ex) when (IsFeeRuleError(ex))
            {
                throw new InvalidOperationException(ex.Message, ex);
            }
            catch (Exception ex)
            {
                throw new Exception($"An error occurred while adjusting student fee head wise: {ex.Message}", ex);
            }
        }

        // 50020 - 50039: checks raised by the fee SPs themselves (Database/FeePhase1, FeePhase3), safe to show to the user
        internal static bool IsFeeRuleError(SqlException ex) => ex.Number is >= 50020 and <= 50039;

        public async Task<IEnumerable<StudentDetailsForFee>> GetStudentDetailsForFeeAsync(StudentDetailsForFeeRequest request)
        {
            try
            {
                using var connection = new SqlConnection(_connectionString);
                var parameters = new DynamicParameters();
                parameters.Add("@ControlNo", request.ControlNo?.Trim() ?? "", DbType.String);
                parameters.Add("@StudentName", request.StudentName?.Trim() ?? "", DbType.String);
                parameters.Add("@SessionId", request.SessionId, DbType.String);
                parameters.Add("@GroupCode", request.GroupCode, DbType.String);
                parameters.Add("@BranchCode", request.BranchCode, DbType.String);
                parameters.Add("@ReceiptDate", request.ReceiptDate);
                parameters.Add("@UpToDate", request.UpToDate);
                var result = (await connection.QueryAsync<StudentDetailsForFee>("dbo.V3M_FIN_GetStudentDetailsForFee",parameters,
                    commandType: CommandType.StoredProcedure
                )).ToList();
                return result;
            }
            catch (Exception ex)
            {
                return Enumerable.Empty<StudentDetailsForFee>();
            }
        }

        public async Task<IEnumerable<FeeCollectionDuesNew>> GetStudentDetailsForFeeDue(GetStudentFeeHeadDuesForAdjustmentRequest request)
        {
            try
            {
                using var connection = new SqlConnection(_connectionString);

                var parameters = new DynamicParameters();

                parameters.Add("@GroupCode", request.GroupCode);
                parameters.Add("@BranchCode", request.BranchCode);  
                parameters.Add("@SessionId", request.SessionId);
                parameters.Add("@StudentId", request.StudentId);
                parameters.Add("@BankAccountId", request.BankAccountId);
                parameters.Add("@TillDate", request.TillDate);

                var result = (await connection.QueryAsync<FeeCollectionDuesNew>(
                    "dbo.V3M_FIN_UspGetStudentFeeHeadDuesForAdjustmentDemo",
                    parameters,
                    commandType: CommandType.StoredProcedure
                )).ToList();
                return result;


            }
            catch (Exception ex)
            {
                return Enumerable.Empty<FeeCollectionDuesNew>();
            }
        }

        // all fee head lines (paid in full too) of the student's partly paid months
        public async Task<IEnumerable<StudentPartPaidMonthLine>> GetStudentPartPaidMonths(GetStudentFeeHeadDuesForAdjustmentRequest request)
        {
            try
            {
                using var connection = new SqlConnection(_connectionString);

                var parameters = new DynamicParameters();
                parameters.Add("@GroupCode", request.GroupCode);
                parameters.Add("@BranchCode", request.BranchCode);
                parameters.Add("@SessionId", request.SessionId);
                parameters.Add("@StudentId", request.StudentId);

                return (await connection.QueryAsync<StudentPartPaidMonthLine>(
                    "dbo.V3M_FIN_GetStudentPartPaidMonths",
                    parameters,
                    commandType: CommandType.StoredProcedure
                )).ToList();
            }
            catch (Exception)
            {
                // the summary is information only; Fee Collection keeps working without it
                return Enumerable.Empty<StudentPartPaidMonthLine>();
            }
        }
        public async Task<IEnumerable<StudentLedgerChallanMiniDetailsResponse>> GetStudentLedgerChallanMiniDetails(StudentLedgerChallanMiniDetailsRequest request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", request.GroupCode);
                param.Add("@BranchCode", request.BranchCode);
                param.Add("@SessionId", request.SessionId);
                param.Add("@ControlNo", request.ControlNo);
                param.Add("@StudentName", request.StudentName);
                return await con.QueryAsync<StudentLedgerChallanMiniDetailsResponse>(
                    "V3M_GetStudentLedgerChallanMiniDetails",
                    param,
                    commandType: CommandType.StoredProcedure);
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                throw;
            }
        }
        public async Task<IEnumerable<StudentChallanResponse>> GetStudentChallanDetails(StudentChallanRequest request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", request.GroupCode);
                param.Add("@BranchCode", request.BranchCode);
                param.Add("@SessionId", request.SessionId);
                param.Add("@StudentId", request.StudentId);
                return await con.QueryAsync<StudentChallanResponse>(
                    "V3M_FIN_GetStudentChallan",
                    param,
                    commandType: CommandType.StoredProcedure);
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                throw;
            }
        }
        public async Task<IEnumerable<StudentReceiptsResponse>> GetStudentReceipts(StudentReceiptsRequest request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", request.GroupCode);
                param.Add("@BranchCode", request.BranchCode);
                param.Add("@SessionId", request.SessionId);
                param.Add("@StudentId", request.StudentId);
                return await con.QueryAsync<StudentReceiptsResponse>(
                    "V3M_FIN_UspGetStudentReceipts",
                    param,
                    commandType: CommandType.StoredProcedure);
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                throw;
            }
        }

        public async Task<IEnumerable<StudentListForBalanceAdjustmentResponse>> GetStudentListForBalanceAdjustment(StudentListForBalanceAdjustmentRequest request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", request.GroupCode);
                param.Add("@BranchCode", request.BranchCode);
                param.Add("@SessionId", request.SessionId);
                param.Add("@ClassCode", request.ClassCode);
                param.Add("@SectionCode", request.SectionCode);
                param.Add("@Gender", request.Gender);
                param.Add("@ControlNo", request.ControlNo);
                param.Add("@FirstName", request.FirstName);
                param.Add("@TransType", request.TransType);
                param.Add("@HasAmount", request.HasAmount);
                return await con.QueryAsync<StudentListForBalanceAdjustmentResponse>(
                    "V3M_FIN_GetStudentListForBalanceAdjustment",
                    param,
                    commandType: CommandType.StoredProcedure);
            }
            catch (SqlException ex) when (ex.Number == 50001)
            {
                // SP validation: TransType is not Advance, Adjustment or Waive Off
                Console.WriteLine($"Exception: {ex.Message}");
                return null;
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                throw;
            }
        }

        public Task<AdjustAdvanceAmountResponse> AdjustAdvanceAmount(AdjustAdvanceAmountRequest request) =>
            ExecuteAdjustBalanceSp("V3M_FIN_UspAdjustAdvanceAmount", request);

        public Task<AdjustAdvanceAmountResponse> AdjustWaiveOffAmount(AdjustAdvanceAmountRequest request) =>
            ExecuteAdjustBalanceSp("V3M_FIN_UspAdjustWaiveOffAmount", request);


        private async Task<AdjustAdvanceAmountResponse> ExecuteAdjustBalanceSp(string procedureName, AdjustAdvanceAmountRequest request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", request.GroupCode, DbType.String, size: 10);
                param.Add("@BranchCode", request.BranchCode, DbType.String, size: 10);
                param.Add("@SessionId", request.SessionId, DbType.Int64);
                param.Add("@StudentId", request.StudentId, DbType.Int64);
                param.Add("@CreatedBy", request.CreatedBy, DbType.String, size: 50);
                param.Add("@AdvAmount", request.AdvAmount, DbType.Decimal, precision: 18, scale: 2);
                param.Add("@en_DetInvoiceId", string.Join(",", request.DetInvoiceIds), DbType.String);
                param.Add("@AdvBalance", dbType: DbType.Decimal, precision: 18, scale: 2, direction: ParameterDirection.Output);

                await con.ExecuteAsync(procedureName, param, commandType: CommandType.StoredProcedure);

                return new AdjustAdvanceAmountResponse
                {
                    AdvBalance = param.Get<decimal?>("@AdvBalance") ?? 0
                };
            }
            catch (SqlException ex) when (IsFeeRuleError(ex))
            {
                throw new InvalidOperationException(ex.Message, ex);
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                throw;
            }
        }

        public async Task<string> PostAdvanceTransaction(AdvanceTransactionRequest request)
        {
            try
            {
                using var connection = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", request.GroupCode);
                param.Add("@BranchCode", request.BranchCode);
                param.Add("@SessionId", request.SessionId);
                param.Add("@TransType", request.TransType);
                param.Add("@StudentId", request.StudentId);
                param.Add("@Amount", request.Amount);
                param.Add("@ToStudentId", request.ToStudentId);
                param.Add("@SourceLedgerId", request.SourceLedgerId);
                param.Add("@PaymentMode", request.PaymentMode);
                param.Add("@PaymentRef", request.PaymentRef);
                param.Add("@PayeeName", request.PayeeName);
                param.Add("@Reason", request.Reason);
                param.Add("@RequestKey", request.RequestKey);
                param.Add("@CreatedBy", request.CreatedBy);
                param.Add("@VoucherNo", dbType: DbType.String, size: 30, direction: ParameterDirection.Output);

                await connection.ExecuteAsync("V3M_FIN_UspPostAdvanceTransaction", param, commandType: CommandType.StoredProcedure);
                return param.Get<string>("@VoucherNo");
            }
            catch (SqlException ex) when (IsFeeRuleError(ex))
            {
                throw new InvalidOperationException(ex.Message, ex);
            }
        }

        public async Task<bool> FillAdvanceAdjustment(AdvanceTransactionRequest request)
        {
            using var connection = new SqlConnection(_connectionString);
            var row = await connection.QueryFirstOrDefaultAsync<AdvanceAdjustmentLine>("V3M_FIN_UspGetAdvanceAdjustment",
                new { request.GroupCode, request.BranchCode, request.SessionId, request.StudentId, TransId = request.SourceLedgerId },
                commandType: CommandType.StoredProcedure);
            if (row == null)
                return false;

            request.Amount = row.Amount;
            request.InvoiceId = row.InvoiceId;
            return true;
        }

        public async Task<StudentAdvanceAccount?> GetStudentAdvanceAccount(StudentAdvanceAccountRequest request)
        {
            using var connection = new SqlConnection(_connectionString);
            using var result = await connection.QueryMultipleAsync("V3M_FIN_UspGetStudentAdvanceAccount",
                new { request.GroupCode, request.BranchCode, request.SessionId, request.StudentNo },
                commandType: CommandType.StoredProcedure);

            var account = await result.ReadFirstOrDefaultAsync<StudentAdvanceAccount>();
            if (account == null)
                return null;

            account.Adjustments = (await result.ReadAsync<AdvanceAdjustmentLine>()).ToList();
            account.Vouchers = (await result.ReadAsync<AdvanceVoucher>()).ToList();
            account.OpenRequests = (await result.ReadAsync<AdvanceOpenRequest>()).ToList();
            return account;
        }
        public async Task<IEnumerable<StudentFeeHeadRemovePaidAmountResponse>> GetStudentFeeHeadRemovePaidAmount(StudentFeeHeadRemovePaidAmountRequest request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", request.GroupCode);
                param.Add("@BranchCode", request.BranchCode);
                param.Add("@SessionId", request.SessionId);
                param.Add("@StudentId", request.StudentId);
                return await con.QueryAsync<StudentFeeHeadRemovePaidAmountResponse>(
                    "V3M_FIN_UspGetStudentFeeHeadRemovePaidAmount",
                    param,
                    commandType: CommandType.StoredProcedure);
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                throw;
            }
        }

    }
}
