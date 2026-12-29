using DomainModel.Admin;
using DomainModel.FinanceMNGT;
using MyApp.Common;
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Threading.Tasks;


namespace ApplicationInterface.FinanceMNGT.FeeMNGT
{
    public interface IStudentFeeRepository
    {
        public Task<IEnumerable<StudentDetailsForFee>> GetStudentDetailsForFeeAsync( StudentDetailsForFeeRequest request);
        public Task<IEnumerable<FeeCollectionDuesNew>> GetStudentDetailsForFeeDue(GetStudentFeeHeadDuesForAdjustmentRequest request);
        public Task<IEnumerable<StudentPartPaidMonthLine>> GetStudentPartPaidMonths(GetStudentFeeHeadDuesForAdjustmentRequest request);
        public Task<AdjustStudentFeeHeadWiseResponse> AdjustStudentFeeHeadWise(AdjustStudentFeeHeadWiseRequest request);
        public Task<IEnumerable<StudentLedgerChallanMiniDetailsResponse>> GetStudentLedgerChallanMiniDetails(StudentLedgerChallanMiniDetailsRequest request);
        public Task<IEnumerable<StudentChallanResponse>> GetStudentChallanDetails(StudentChallanRequest request);
        public Task<IEnumerable<StudentReceiptsResponse>> GetStudentReceipts(StudentReceiptsRequest request);
        public Task<IEnumerable<StudentListForBalanceAdjustmentResponse>> GetStudentListForBalanceAdjustment(StudentListForBalanceAdjustmentRequest request);
        public Task<AdjustAdvanceAmountResponse> AdjustAdvanceAmount(AdjustAdvanceAmountRequest request);
        public Task<AdjustAdvanceAmountResponse> AdjustWaiveOffAmount(AdjustAdvanceAmountRequest request);

        // advance transfer / refund / reversal of an adjustment, returns the voucher no.
        // InvalidOperationException = why it was not saved (for the user)
        Task<string> PostAdvanceTransaction(AdvanceTransactionRequest request);
        // reversal: sets Amount and InvoiceId from the ledger row (SourceLedgerId); false = not an adjustment of this student
        Task<bool> FillAdvanceAdjustment(AdvanceTransactionRequest request);
        Task<StudentAdvanceAccount?> GetStudentAdvanceAccount(StudentAdvanceAccountRequest request);
        public Task<IEnumerable<StudentFeeHeadRemovePaidAmountResponse>> GetStudentFeeHeadRemovePaidAmount(StudentFeeHeadRemovePaidAmountRequest request);


    }
}
