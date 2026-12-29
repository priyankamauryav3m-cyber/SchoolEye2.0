using DomainModel.FinanceMNGT;
using System.Collections.Generic;
using System.Threading.Tasks;


namespace ApplicationInterface.FinanceMNGT.FeeMNGT
{

    public interface IStudentFeeReceiptRepository
    {
        Task<IEnumerable<StudentFeeReceiptListResponse>> GetStudentFeeReceiptList(StudentFeeReceiptListRequest request);

        Task<IEnumerable<ClassGroupResponse>> GetClassGroup(ClassGroupRequest request);

        Task<StudentReceiptByIdResponse?> GetStudentReceiptById(StudentReceiptByIdRequest request);

        Task<IEnumerable<ReceiptDetailResponse>> GetReceiptDetail(StudentReceiptByIdRequest request);
         Task<List<StudentReceiptHeadWiseResponse>> GetWithModeReceiptHeadWiseDetail(StudentReceiptHeadWiseRequest request);

        Task<int> GenerateReceiptChqBounceChallan(ReceiptChqBounceRequest request);

        // InvalidOperationException = the receipt cannot be cancelled, its invoice is cancelled (for the user)
        Task CheckReceiptCancel(long receiptId, string? groupCode, string? branchCode);
        Task<CancelStudentReceiptResponse> CancelStudentReceipt(CancelStudentReceiptRequest request, bool previewOnly = false);

        Task<IEnumerable<ChqCombineReportResponse>> GetChqCombineReport(StudentChequeReportRequest request);

        // Collection Report: receipts of the period + earlier receipts cancelled / refunded / bounced in it
        Task<StudentCollectionReport> GetStudentCollectionReport(StudentFeeReceiptListRequest request);

        Task<IEnumerable<PrintViewStudentReceiptResponse>> GetPrintViewStudentReceipts(StudentChequeReportRequest request);

        Task<StudentReceiptForEditResponse?> GetStudentReceiptForEdit(StudentReceiptByIdRequest request);

        Task<EditStudentReceiptResponse> EditStudentReceipt(EditStudentReceiptRequest request, bool previewOnly = false);

        Task<ReceiptRefundContactsResponse?> GetReceiptRefundContacts(StudentReceiptByIdRequest request);

        Task<SendReceiptRefundOtpResponse> SendReceiptRefundOtp(SendReceiptRefundOtpRequest request);

        Task<byte[]?> GenerateRefundReceiptPdf(StudentReceiptByIdRequest request);

        Task<string?> SendRefundConfirmation(StudentReceiptByIdRequest request);
    }
}
