using ClosedXML.Excel;
using ApplicationInterface.FinanceMNGT.FeeMNGT;
using Dapper;
using DocumentFormat.OpenXml.EMMA;
using DocumentFormat.OpenXml.InkML;
using DomainModel.FinanceMNGT;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using MyApp.Common;
using System;
using System.Collections.Generic;
using System.Data;
using System.Linq;
using System.Text;
using System.Threading.Tasks;

namespace Infrastructure.FinanceMNGT.FeeMNGT
{
    public class StudentInvoiceService : IStudentInvoiceRepository
    {
        private readonly string _connectionString;
        public StudentInvoiceService(IConfiguration configuration)
        {
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString")
                ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
        }
        public async Task<IEnumerable<StudentFeeInvoiceResponseModel>> GetStudentForInvoiceGenerate(StudentForInvoiceRequestModel requestModel)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var parameters = new DynamicParameters();
                parameters.Add("@GroupCode", requestModel.GroupCode);
                parameters.Add("@BranchCode", requestModel.BranchCode);
                parameters.Add("@SessionId", requestModel.SessionId);
                parameters.Add("@ClassCode", requestModel.ClassCode);
                parameters.Add("@Section", requestModel.Section);
                parameters.Add("@StudentName", requestModel.StudentName);
                parameters.Add("@PeriodType", requestModel.PeriodType);
                parameters.Add("@PeriodId", requestModel.PeriodId);
                parameters.Add("@SocietyId", requestModel.SocietyId);
                parameters.Add("@StudentNo", requestModel.StudentNo);
                parameters.Add("@IsGenerated", requestModel.IsGenerated);
                parameters.Add("@StudentCategory", requestModel.StudentCategory);
                var result = await con.QueryAsync<StudentFeeInvoiceResponseModel>(
                "USP_GetStudentForFeeChallan",
                    parameters,
                    commandType: CommandType.StoredProcedure
                );
                return result.ToList();
            }
            catch (Exception ex)
            {
                throw new Exception("Error while fetching Promotion list", ex);
            }
        }
        public async Task<int> SaveStudentChallanGenerateData(StudentInvoice request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var parameters = new DynamicParameters();
                parameters.Add("@GroupCode", request.GroupCode);
                parameters.Add("@BranchCode", request.BranchCode);
                parameters.Add("@SessionId", request.SessionId);
                parameters.Add("@SelectedClasses", request.ClassCode);
                parameters.Add("@PeriodIds", request.PeriodId);
                parameters.Add("@CreatedBy", request.CreatedBy);
                parameters.Add("@SocietyId", request.SocietyId);
                parameters.Add("@PeriodType", request.PeriodType);
                parameters.Add("@StudentIds", request.StudentId);
                parameters.Add("@InvoiceTypeId", request.InvoiceTypeId);
                parameters.Add("@InvoiceFor", request.InvoiceFor);
                // all classes x all periods runs for minutes; the default 30 sec timeout aborted it half way
                // number of invoices really made: students can be skipped (other period type, already generated)
                parameters.Add("@GeneratedCount", dbType: DbType.Int32, direction: ParameterDirection.Output);
                await con.ExecuteAsync("Usp_GenerateStudentChallanForAllClassWithTemplate", parameters,
                    commandType: CommandType.StoredProcedure, commandTimeout: 900);
                return parameters.Get<int?>("@GeneratedCount") ?? 0;
            }
            catch (Exception ex)
            {
                throw new Exception("Error while generating challan.", ex);
            }
        }
        public async Task<List<InvoiceTypeModel>> GetInvoiceTypeList()
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                string query = @" SELECT InvoiceTypeId, InvoiceTypeName, IsValid, CreatedDate FROM V3M_FIN_MstInvoicetype WHERE IsValid = 1 AND InvoiceTypeId NOT IN (4, 5, 6, 7);";
                var result = await con.QueryAsync<InvoiceTypeModel>(query);
                return result.ToList();
            }
            catch (Exception)
            {
                throw;
            }
        }
        public async Task<IEnumerable<StudentClassModal>> GetStudentsByClassAsync(SearchAnyRequestModel searchAnyRequest)
        {
            try
            {
                using var db = new SqlConnection(_connectionString);
                var parameters = new DynamicParameters();
                parameters.Add("@GroupCode", searchAnyRequest.GroupCode);
                parameters.Add("@BranchCode", searchAnyRequest.BranchCode);
                parameters.Add("@SessionId", searchAnyRequest.SessionId);
                parameters.Add("@ClassCode", searchAnyRequest.RequestName);
                return await db.QueryAsync<StudentClassModal>(
                    "USP_GetStudentsByClass",
                    parameters,
                    commandType: CommandType.StoredProcedure
                );
            }
            catch (Exception ex)
            {
                throw new Exception("Error while fetching Class list", ex);
            }
        }
        public async Task<IEnumerable<StudentDuesModel>> GetStudentInvoiceDuesData(StudentInvoiceDuesRequest request)
        {
            try
            {
                using var db = new SqlConnection(_connectionString);
                var parameters = new DynamicParameters();
                parameters.Add("@GroupCode", request.GroupCode);
                parameters.Add("@BranchCode", request.BranchCode);
                parameters.Add("@SessionId", request.SessionId);
                parameters.Add("@ClassCode", request.ClassCode);
                parameters.Add("@SectionId", request.SectionId);
                parameters.Add("@StudentNo", request.StudentNo);
                parameters.Add("@PeriodId", request.PeriodId);
                parameters.Add("@SocietyId", request.SocietyId);
                parameters.Add("@Status", request.Status);
                parameters.Add("@PeriodType", request.PeriodType);
                parameters.Add("@DuesAmountCheck", request.DuesAmountCheck);
                parameters.Add("@RoleName", request.RoleName);
                parameters.Add("@EmployeeId", request.EmployeeId);
                parameters.Add("@IsWithLateFee", request.IsWithLateFee);
                parameters.Add("@StudentCategory", request.StudentCategory);
                parameters.Add("@DuesAmount", request.DuesAmount);
                var result = await db.QueryAsync<StudentDuesModel>(
                    "USP_GetStudentInvoiceDues",
                    parameters,
                    commandType: CommandType.StoredProcedure);
                return result;
            }
            catch (SqlException ex)
            {
                throw new Exception($"Database Error: {ex.Message}", ex);
            }
            catch (Exception ex)
            {
                throw new Exception($"Error: {ex.Message}", ex);
            }
        }
        public async Task<IEnumerable<InvoiceDetailsResponse>> GetInvoiceDetailsAsync(SearchAnyRequestModel RequestModel)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", RequestModel.GroupCode);
                param.Add("@BranchCode", RequestModel.BranchCode);
                param.Add("@InvoiceId", RequestModel.RequestName);
                param.Add("@InvType", RequestModel.RequestId);
                param.Add("@IsForBalPrint", RequestModel.IsActive);
                param.Add("@ValueType", RequestModel.RequestName2);
                using var multi = await con.QueryMultipleAsync("V3M_FIN_GetInvoiceMasterDetails", param, commandType: CommandType.StoredProcedure);
                var masterList = (await multi.ReadAsync<InvoiceMasterModel>()).ToList() ?? new();
                var feeHeadList = multi.IsConsumed ? new List<InvoiceFeeHeadModel>() : (await multi.ReadAsync<InvoiceFeeHeadModel>()).ToList();
                if (!masterList.Any())
                    return Enumerable.Empty<InvoiceDetailsResponse>();
                var responseList = masterList.GroupBy(m => m.InvoiceId).Select(g => new InvoiceDetailsResponse
                { InvoiceMaster = g.ToList(), FeeHeadList = feeHeadList.Where(f => f.InvoiceId == g.Key).ToList() }).ToList();
                return responseList;
            }
            catch (SqlException ex)
            {
                throw new Exception($"Database Error: {ex.Message}", ex);
            }
            catch (Exception ex)
            {
                throw new Exception($"Error: {ex.Message}", ex);
            }
        }
        public async Task<IEnumerable<SearchStudentBalanceDto>> GetStudentGenerateInvoiceFee(SearchStudentBalanceDto request)
        {
            try
            {
                using var db = new SqlConnection(_connectionString);
                var parameters = new DynamicParameters();
                parameters.Add("@GroupCode", request.GroupCode);
                parameters.Add("@BranchCode", request.BranchCode);
                parameters.Add("@SessionId", request.SessionId);
                parameters.Add("@ClassCode", request.ClassCode);
                parameters.Add("@SectionId", request.SectionId);
                parameters.Add("@StudentNo", request.StudentNo);
                parameters.Add("@PeriodId", request.PeriodId);
                parameters.Add("@FeeTemplateId", request.TemplateId);
                parameters.Add("@PeriodType", request.PeriodType);
                parameters.Add("@InvType", request.InvType);
                var result = await db.QueryAsync<SearchStudentBalanceDto>(
                    "USP_FINGetStudentBalanceList",
                    parameters,
                    commandType: CommandType.StoredProcedure);
                return result;
            }
            catch (SqlException ex)
            {
                throw new Exception($"Database Error: {ex.Message}", ex);
            }
            catch (Exception ex)
            {
                throw new Exception($"Error: {ex.Message}", ex);
            }
        }
        public async Task<int> StudentUpdateChallanDueDate(ChallanDueDateModal request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var parameters = new DynamicParameters();
                parameters.Add("@GroupCode", request.GroupCode);
                parameters.Add("@BranchCode", request.BranchCode);
                parameters.Add("@InvoiceId", request.InvoiceId);
                parameters.Add("@DueDate", request.DueDate);
                parameters.Add("@UpdatedBy", request.UpdatedBy);
                parameters.Add("@Result",
                               dbType: DbType.String,
                               size: 5,
                               direction: ParameterDirection.Output);
                await con.ExecuteAsync("FIN_Usp_UpdateChallanDueDate", parameters,
                    commandType: CommandType.StoredProcedure);
                string result = parameters.Get<string>("@Result");

                return Convert.ToInt32(result);
            }
            catch (Exception ex)
            {
                throw new Exception("Error while updating challan due date.", ex);
            }
        }

        public async Task<IEnumerable<FeeHeadDropdownModel>> GetFeeHeadDropdown(SearchAnyRequestModel searchAnyRequest)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();

                param.Add("@GroupCode", searchAnyRequest.GroupCode);
                param.Add("@BranchCode", searchAnyRequest.BranchCode);
                param.Add("@SessionId", searchAnyRequest.SessionId);
                param.Add("@TemplateId", searchAnyRequest.RequestId);
                var result = await con.QueryAsync<FeeHeadDropdownModel>("USP_GetFeeCollectionConfig", param);
                return result.ToList();
            }
            catch (Exception ex)
            {
                throw new Exception("Error while updating challan due date.", ex);
            }
        }
        public async Task<IEnumerable<TransportSelectMonthModel>> GetMonthWithTranspoet(SearchAnyRequestModel searchAnyRequest)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                string sql = @"SELECT * FROM TPT_FeeMonthConfig WHERE StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1";
                return await con.QueryAsync<TransportSelectMonthModel>(sql, new
                {
                    searchAnyRequest.StudentId, 
                    searchAnyRequest.SessionId
                });
            }
            catch (Exception)
            {
                throw;
            }
        }
        public async Task<int> AddFeeHeadToStudentChallanData(FeeHeadToStudentChallan request)
        {
            try
            {
                
                using var con = new SqlConnection(_connectionString);
                await con.OpenAsync();
                var dt = new DataTable();
                dt.Columns.Add("MonthNo", typeof(int));
                foreach (var month in request.MonthNo.Where(m => m >= 1 && m <= 12).Distinct()) { dt.Rows.Add(month); }
                var parameters = new DynamicParameters();
                parameters.Add("@StudentId", request.StudentId);
                parameters.Add("@InvoiceId", request.InvoiceId);
                parameters.Add("@HeadId", request.HeadId);
                parameters.Add("@HeadAmount", request.HeadAmount);
                parameters.Add("@CreatedBy", request.CreatedBy);
                parameters.Add("@Narration1", request.Narration1);
                parameters.Add("@MonthNo", dt.AsTableValuedParameter("dbo.TVP_MonthNo"));
                parameters.Add("@Result", dbType: DbType.Int32, direction: ParameterDirection.Output);
                await con.ExecuteAsync("FIN_Usp_AddFeeHeadToStudentChallan", parameters, commandType: CommandType.StoredProcedure);
                int? result = parameters.Get<int?>("@Result");
                return result ?? 0;
            }
            catch (SqlException ex)
            {
                throw new Exception("Database error while adding Fee Head to Student Challan.", ex);
            }
            catch (Exception ex)
            {
                throw new Exception("Unexpected error while adding Fee Head to Student Challan.", ex);
            }
        }
        public async Task<int> RemoveFeeHeadToStudentChallanData(FeeHeadToStudentChallan request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                await con.OpenAsync();
                var parameters = new DynamicParameters();
                parameters.Add("@StudentId", request.StudentId);
                parameters.Add("@InvoiceId", request.InvoiceId);
                parameters.Add("@HeadId", request.HeadId);
                parameters.Add("@MonthNo", request.SelectMonthNo);
                parameters.Add("@CreatedBy", request.CreatedBy);
                parameters.Add("@Narration1", request.Narration1);
                parameters.Add("@Result", dbType: DbType.Int32, direction: ParameterDirection.Output);
                parameters.Add("@AllowPaidHead", request.AllowPaidHead);
                await con.ExecuteAsync("FIN_Usp_RemoveFeeHeadFromChallan", parameters, commandType: CommandType.StoredProcedure);
                int? result = parameters.Get<int?>("@Result");
                return result ?? 0;
            }
            catch (SqlException ex)
            {
                throw new Exception("Database error while adding Fee Head to Student Challan.", ex);
            }
            catch (Exception ex)
            {
                throw new Exception("Unexpected error while adding Fee Head to Student Challan.", ex);
            }
        }
        public async Task<IEnumerable<InvoiceFeeheadMonthNoResponse>> GetInvoiceFeeheadMonthNo(InvoiceFeeheadMonthNoRequest request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", request.GroupCode);
                param.Add("@BranchCode", request.BranchCode);
                param.Add("@SessionId", request.SessionId);
                param.Add("@StudentId", request.StudentId);
                param.Add("@FeeHeadId", request.FeeHeadId);

                return await con.QueryAsync<InvoiceFeeheadMonthNoResponse>(
                    "V3M_FIN_UspGetInvoicedFeeHeadMonths",
                    param,
                    commandType: CommandType.StoredProcedure);
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                throw;
            }
        }

        public async Task<ApplyStudentConcessionOnChallanResponse> ApplyStudentConcessionOnChallanData(ApplyStudentConcessionOnChallanRequest request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", request.GroupCode);
                param.Add("@BranchCode", request.BranchCode);
                param.Add("@SessionId", request.SessionId);
                param.Add("@InvoiceId", request.InvoiceId);
                param.Add("@CreatedBy", request.CreatedBy);
                param.Add("@Narration", request.Narration);
                param.Add("@StudentId", request.StudentId);
                param.Add("@ConcessionIds", request.ConcessionId);
                param.Add("@AppliedConcessionIds", dbType: DbType.String, size: 50, direction: ParameterDirection.Output);
                param.Add("@SkippedConcessionIds", dbType: DbType.String, size: 50, direction: ParameterDirection.Output);
                param.Add("@ResultMessage", dbType: DbType.String, size: 1000, direction: ParameterDirection.Output);
                param.Add("@ResultValue", dbType: DbType.Int32, direction: ParameterDirection.Output);

                await con.ExecuteAsync(
                    "V3M_FIN_UspApplyStudentConcessionOnChallan",
                    param,
                    commandType: CommandType.StoredProcedure);

                return new ApplyStudentConcessionOnChallanResponse
                {
                    ResultValue = param.Get<int>("@ResultValue"),
                    AppliedConcessionIds = param.Get<string>("@AppliedConcessionIds"),
                    SkippedConcessionIds = param.Get<string>("@SkippedConcessionIds"),
                    ResultMessage = param.Get<string>("@ResultMessage")
                };
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                throw;
            }
        }
        public async Task<List<StudentMappedConcessionDto>> GetStudentMappedConcession(SearchAnyRequestModel searchAnyRequest)
        {
            using (var connection = new SqlConnection(_connectionString))
            {
                var parameters = new DynamicParameters();
                parameters.Add("@GroupCode", searchAnyRequest.GroupCode);
                parameters.Add("@BranchCode", searchAnyRequest.BranchCode); 
                parameters.Add("@StudentId", searchAnyRequest.StudentId);
                parameters.Add("@SessionId", searchAnyRequest.SessionId);

                var result = await connection.QueryAsync<StudentMappedConcessionDto>(
                    "USP_GetStudentMappedApprovedConcession",
                    parameters,
                    commandType: CommandType.StoredProcedure
                );

                return result.ToList();
            }
        }
        public async Task<int> RemoveStudentConcessionFromInvoice(RemoveStudentConcessionFromInvoiceRequest request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", request.GroupCode);
                param.Add("@BranchCode", request.BranchCode);
                param.Add("@SessionId", request.SessionId);
                param.Add("@InvoiceId", request.InvoiceId);
                param.Add("@CreatedBy", request.CreatedBy);
                param.Add("@Narration", request.Narration);
                param.Add("@ResultValue", dbType: DbType.Int32, direction: ParameterDirection.Output);

                await con.ExecuteAsync(
                    "V3M_FIN_UspRemoveStudentConcessionFromInvoice",
                    param,
                    commandType: CommandType.StoredProcedure);

                return param.Get<int>("@ResultValue");  
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                throw;
            }
        }

        public async Task<IEnumerable<StudentLedgerResponse>> GetStudentLedgerNewData(StudentLedgerRequest request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", request.GroupCode);
                param.Add("@BranchCode", request.BranchCode);
                param.Add("@SessionId", request.SessionId);
                param.Add("@StudentNo", request.StudentNo);
                param.Add("@StudentName", request.StudentName);
                return await con.QueryAsync<StudentLedgerResponse>(
                    "V3M_FIN_UspGetStudentLedger",
                    param,
                    commandType: CommandType.StoredProcedure);
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                throw;
            }
        }

        public async Task<IEnumerable<FeeHeadLedgerResponse>> GetFeeHeadLedger(FeeHeadLedgerRequest request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", request.GroupCode);
                param.Add("@BranchCode", request.BranchCode);
                param.Add("@SessionId", request.SessionId);
                param.Add("@ControlNo", request.ControlNo);
                param.Add("@chkDateRangeFlag", request.ChkDateRangeFlag);
                param.Add("@DateFrom", request.DateFrom);
                param.Add("@DateTo", request.DateTo);
                param.Add("@FeeHeadId", request.FeeHeadId);
                return await con.QueryAsync<FeeHeadLedgerResponse>(
                    "V3M_FIN_UspGetFeeHeadLedger",
                    param,
                    commandType: CommandType.StoredProcedure);
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                throw;
            }
        }

        // same columns, rows and total as the Fee Head Ledger page
        public async Task<byte[]> ExportFeeHeadLedger(FeeHeadLedgerRequest request)
        {
            var rows = await GetFeeHeadLedger(request);
            if (!string.IsNullOrEmpty(request.SearchText))
                rows = rows.Where(x => x.Matches(request.SearchText));

            var sheet = new FeeReportSheet
            {
                Name = "Fee Head Ledger",
                Columns = new[] { "TransId", "Fee Head", "Trans Date", "Month For", "Amount", "Narration", "Trans Type", "StudentNo", "Name", "Class", "EnteredVia" }
                    .Select(x => x == "Amount" ? new FeeReportColumn(x, FeeReportCellKind.Money, total: true) : new FeeReportColumn(x)).ToList(),
                Rows = rows.Select(x => new FeeReportRow
                {
                    Cells = new object?[] { (decimal)x.TransId, x.FeeHeadName, x.TransDate.ToString("dd-MM-yyyy"), x.MonthNoFor, x.Amount, x.Narration, x.TransType, x.StudentNo, x.StudentName, x.ClassName, x.EnteredVia }
                }).ToList()
            };
            sheet.Description = $"{sheet.Rows.Count} entries. Total = dues less received and advance.";

            using var workbook = new XLWorkbook();
            AddPositionSheet(workbook, sheet, $"Fee Head Ledger ({request.DateFrom:dd-MM-yyyy} to {request.DateTo:dd-MM-yyyy})");

            // total row: a negative total is an advance, shown without minus as on the page
            const int amountColumn = 4;
            var total = sheet.ColumnTotal(amountColumn);
            var totalRow = workbook.Worksheet(1).Row(sheet.Rows.Count + 4);
            totalRow.Cell(1).Value = BalanceDisplay.Label(total, "Total Due", "Total Advance");
            totalRow.Cell(amountColumn + 1).Value = BalanceDisplay.Amount(total);

            using var stream = new MemoryStream();
            workbook.SaveAs(stream);
            return stream.ToArray();
        }
        public async Task<int> CancelGeneratedStudentChallan(CancelGeneratedStudentChallanRequest request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@InvoiceId", request.InvoiceId);
                param.Add("@Createdby", request.CreatedBy);
                param.Add("@Narration1", request.Narration1);
                param.Add("@UserGroupCode", request.GroupCode);
                param.Add("@UserBranchCode", request.BranchCode);
                param.Add("@ReturnValue", dbType: DbType.Int32, direction: ParameterDirection.ReturnValue);
                await con.ExecuteAsync(
                    "Usp_CancelGeneratedStudentChallan",
                    param,
                    commandType: CommandType.StoredProcedure);
                // 0 = cancelled, negative = why it was not (rows affected can't tell it)
                return param.Get<int>("@ReturnValue");

            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                throw;
            }
        }

        public async Task ReopenStudentChallan(ReopenStudentChallanRequest request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                await con.ExecuteAsync("V3M_FIN_UspReopenStudentChallan",
                    new { request.GroupCode, request.BranchCode, request.InvoiceId, request.CreatedBy, request.Reason },
                    commandType: CommandType.StoredProcedure);
            }
            catch (SqlException ex) when (StudentFeeService.IsFeeRuleError(ex))
            {
                throw new InvalidOperationException(ex.Message, ex);
            }
        }

        public async Task<FeePositionReportData> GetFeePositionReport(FeePositionReportRequest request)
        {
            using var con = new SqlConnection(_connectionString);
            using var result = await con.QueryMultipleAsync("V3M_FIN_UspGetFeePositionReport", new
            {
                request.GroupCode,
                request.BranchCode,
                request.SessionId,
                request.FromDate,
                request.ToDate,
                request.ClassCode,
                request.StudentNo,
                request.FeeHeadId
            }, commandType: CommandType.StoredProcedure);

            var report = new FeePositionReportData
            {
                Heads = (await result.ReadAsync<FeePositionHeadRow>()).ToList(),
                Advances = (await result.ReadAsync<FeePositionAdvanceRow>()).ToList(),
                Movements = (await result.ReadAsync<FeePositionMovementRow>()).ToList()
            };

            // ledger rows of the same period and filters ("Transactions" tab / sheet, student popup)
            report.Transactions = (await con.QueryAsync<FeeTransactionRow>("V3M_FIN_UspGetFeeTransactionList", new
            {
                request.GroupCode,
                request.BranchCode,
                request.SessionId,
                request.FromDate,
                request.ToDate,
                request.ClassCode,
                request.StudentNo,
                request.FeeHeadId
            }, commandType: CommandType.StoredProcedure)).ToList();
            return report;
        }

        public async Task<List<FeeTransactionRow>> GetFeeTransactions(FeeTransactionRequest request)
        {
            using var con = new SqlConnection(_connectionString);
            return (await con.QueryAsync<FeeTransactionRow>("V3M_FIN_UspGetFeeTransactionList", new
            {
                request.GroupCode,
                request.BranchCode,
                request.SessionId,
                request.StudentId,
                request.FromDate,
                request.ToDate,
                request.FromTransId,
                request.ToTransId
            }, commandType: CommandType.StoredProcedure)).ToList();
        }

        public async Task<FeeReconciliationData> GetFeeReconciliation(FeeReconciliationRequest request)
        {
            using var con = new SqlConnection(_connectionString);
            using var result = await con.QueryMultipleAsync("V3M_FIN_UspGetFeeReconciliation",
                new { request.GroupCode, request.BranchCode, request.SessionId }, commandType: CommandType.StoredProcedure);

            return new FeeReconciliationData
            {
                Totals = await result.ReadSingleAsync<FeeReconciliationTotals>(),
                Students = (await result.ReadAsync<FeeReconciliationStudentRow>()).ToList(),
                Invoices = (await result.ReadAsync<FeeReconciliationInvoiceRow>()).ToList(),
                Receipts = (await result.ReadAsync<FeeReconciliationReceiptRow>()).ToList()
            };
        }

        public async Task<List<FeeAuditTrailRow>> GetFeeAuditTrail(FeeAuditTrailRequest request)
        {
            using var con = new SqlConnection(_connectionString);
            return (await con.QueryAsync<FeeAuditTrailRow>("V3M_FIN_UspGetFeeAuditTrail", new
            {
                request.GroupCode,
                request.BranchCode,
                request.SessionId,
                request.FromDate,
                request.ToDate,
                request.StudentNo,
                request.EventType
            }, commandType: CommandType.StoredProcedure)).ToList();
        }

        // one audit trail entry: which table it wrote to and what happened there
        public async Task<List<FeeEventTableRow>> GetFeeEventDetail(FeeEventDetailRequest request)
        {
            using var con = new SqlConnection(_connectionString);
            return (await con.QueryAsync<FeeEventTableRow>("V3M_FIN_UspGetFeeEventDetail", new
            {
                request.GroupCode,
                request.BranchCode,
                request.SessionId,
                request.StudentId,
                request.FromTransId,
                request.ToTransId
            }, commandType: CommandType.StoredProcedure)).ToList();
        }

        public async Task<byte[]> ExportFeePositionReport(FeePositionReportRequest request)
        {
            var report = await GetFeePositionReport(request);
            var period = $"{request.FromDate:dd-MM-yyyy} to {request.ToDate:dd-MM-yyyy}";

            // same sheets as the tabs on the screen
            using var workbook = new XLWorkbook();
            foreach (var sheet in FeePositionSheets.Build(report, request.FromDate!.Value, request.ToDate!.Value))
                AddPositionSheet(workbook, sheet, $"{sheet.Name} ({period})");

            using var stream = new MemoryStream();
            workbook.SaveAs(stream);
            return stream.ToArray();
        }

        // title, description, header, rows and a total row of the amount columns
        private static void AddPositionSheet(XLWorkbook workbook, FeeReportSheet sheet, string title)
        {
            var columns = sheet.Columns.Count;
            var ws = workbook.AddWorksheet(sheet.Name.Length > 31 ? sheet.Name[..31] : sheet.Name);
            ws.Range(1, 1, 1, columns).Merge();
            ws.Cell(1, 1).Value = title;
            ws.Cell(1, 1).Style.Font.Bold = true;
            ws.Cell(1, 1).Style.Font.FontSize = 14;
            ws.Range(2, 1, 2, columns).Merge();
            ws.Cell(2, 1).Value = sheet.Description;
            ws.Cell(2, 1).Style.Font.Italic = true;

            for (var c = 0; c < columns; c++)
                ws.Cell(3, c + 1).Value = sheet.Columns[c].Header;
            var head = ws.Range(3, 1, 3, columns);
            head.Style.Font.Bold = true;
            head.Style.Fill.BackgroundColor = XLColor.FromHtml("#DCE6F1");

            var r = 4;
            foreach (var row in sheet.Rows)
            {
                for (var c = 0; c < columns; c++)
                {
                    var cell = ws.Cell(r, c + 1);
                    switch (c < row.Cells.Length ? row.Cells[c] : null)
                    {
                        case decimal d: cell.Value = d; break;
                        case int i: cell.Value = i; break;
                        case null: break;
                        case var v: cell.Value = v.ToString(); break;
                    }
                }
                r++;
            }

            ws.Cell(r, 1).Value = "Total";
            for (var c = 0; c < columns; c++)
            {
                if (sheet.Columns[c].Total)
                    ws.Cell(r, c + 1).Value = sheet.ColumnTotal(c);
            }
            ws.Range(r, 1, r, columns).Style.Font.Bold = true;

            for (var c = 0; c < columns; c++)
            {
                if (sheet.Columns[c].IsAmount)
                    ws.Range(4, c + 1, r, c + 1).Style.NumberFormat.Format = "\"₹\"#,##0.00;[Red]-\"₹\"#,##0.00";
            }
            var table = ws.Range(3, 1, r, columns);
            table.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            table.Style.Border.InsideBorder = XLBorderStyleValues.Thin;
            ws.SheetView.FreezeRows(3);
            ws.Columns().AdjustToContents();
        }
    }
}
