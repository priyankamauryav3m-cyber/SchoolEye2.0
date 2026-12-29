using DomainModel.FinanceMNGT;
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Threading.Tasks;

namespace ApplicationInterface.FinanceMNGT.FeeMNGT
{
    public interface IStudentInvoiceRepository
    {
        public Task<IEnumerable<StudentFeeInvoiceResponseModel>> GetStudentForInvoiceGenerate(StudentForInvoiceRequestModel requestModel);
        public Task<int> SaveStudentChallanGenerateData(StudentInvoice request);
        public Task<List<InvoiceTypeModel>> GetInvoiceTypeList();
        public Task<IEnumerable<StudentClassModal>> GetStudentsByClassAsync(SearchAnyRequestModel searchAnyRequest);
        public Task<IEnumerable<StudentDuesModel>> GetStudentInvoiceDuesData(StudentInvoiceDuesRequest request);
        public Task<IEnumerable<SearchStudentBalanceDto>> GetStudentGenerateInvoiceFee(SearchStudentBalanceDto request);
        public Task<int> StudentUpdateChallanDueDate(ChallanDueDateModal request);

        Task<IEnumerable<InvoiceDetailsResponse>> GetInvoiceDetailsAsync(SearchAnyRequestModel RequestModel);
        public Task<IEnumerable<FeeHeadDropdownModel>> GetFeeHeadDropdown(SearchAnyRequestModel searchAnyRequest);
        public Task<IEnumerable<TransportSelectMonthModel>> GetMonthWithTranspoet(SearchAnyRequestModel searchAnyRequest);
        public Task<int> AddFeeHeadToStudentChallanData(FeeHeadToStudentChallan request);
        public Task<int> RemoveFeeHeadToStudentChallanData(FeeHeadToStudentChallan request);
        public Task<ApplyStudentConcessionOnChallanResponse> ApplyStudentConcessionOnChallanData(ApplyStudentConcessionOnChallanRequest request);
        Task<IEnumerable<InvoiceFeeheadMonthNoResponse>> GetInvoiceFeeheadMonthNo(InvoiceFeeheadMonthNoRequest request);
        public Task<List<StudentMappedConcessionDto>> GetStudentMappedConcession(SearchAnyRequestModel searchAnyRequest);
        public Task<int> RemoveStudentConcessionFromInvoice(RemoveStudentConcessionFromInvoiceRequest request);
        public Task<IEnumerable<StudentLedgerResponse>> GetStudentLedgerNewData(StudentLedgerRequest request);
        public Task<IEnumerable<FeeHeadLedgerResponse>> GetFeeHeadLedger(FeeHeadLedgerRequest request);
        Task<byte[]> ExportFeeHeadLedger(FeeHeadLedgerRequest request);
        public Task<int> CancelGeneratedStudentChallan(CancelGeneratedStudentChallanRequest request);

        // InvalidOperationException = why it cannot be reopened (for the user)
        Task ReopenStudentChallan(ReopenStudentChallanRequest request);
        Task<FeePositionReportData> GetFeePositionReport(FeePositionReportRequest request);
        Task<byte[]> ExportFeePositionReport(FeePositionReportRequest request);
        Task<List<FeeTransactionRow>> GetFeeTransactions(FeeTransactionRequest request);
        Task<FeeReconciliationData> GetFeeReconciliation(FeeReconciliationRequest request);
        Task<List<FeeAuditTrailRow>> GetFeeAuditTrail(FeeAuditTrailRequest request);
        Task<List<FeeEventTableRow>> GetFeeEventDetail(FeeEventDetailRequest request);


    }
}
