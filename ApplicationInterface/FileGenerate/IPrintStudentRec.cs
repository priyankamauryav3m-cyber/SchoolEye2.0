    using DomainModel.Admin;
using DomainModel.FinanceMNGT;
using DomainModel.SchoolAdmin;
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Threading.Tasks;

namespace ApplicationInterface.GenerateFile
{
    public interface IPrintStudentRec
    {
        public Task<byte[]> GenerateStudentPdf(RegistrationDto students);
        public Task<byte[]> GenerateStudentListPdf(List<RegistrationDto> students);
        public Task<byte[]> GenerateStudentExcel(List<RegistrationDto> students);
        public Task<byte[]> GenerateStudentListExcel(List<RegistrationDto> students);
        public Task<byte[]> GenerateRegistrationExcel(List<RegistrationDto> students);
        public Task<byte[]> GenerateAdmissionSlip(List<StudentListResponse> model);
        public Task<byte[]> ExportStudentReport(List<StudentListResponse> model);
        public Task<byte[]> ExportStudentPeriodType(List<IMSWFTPeriodType> model);
        public Task<byte[]> ExportStudentToExcel(List<StudentListResponse> model);
        public Task<byte[]> GenerateRegForms(List<StudentListResponse> model);
        public Task<byte[]> BonafideCertificate(StudentListResponse model);
        public Task<byte[]> GenerateStudentEnqueryListExcelData(List<EnquiryListResponseDto> students);
        public Task<byte[]> GenerateStudentEnquerySummaryData(List<EnquirySummaryTableResponse> students);
        public Task<byte[]> GenerateStudentConcessionListExcelData(List<StudentWithConcessionDto> students);
        public Task<byte[]> GenerateStudentMapTransportListExcelData(List<TransportStudentDataModel> students);
        public Task<byte[]> GenerateStudentNotPromotedlistData(List<StudentNotPromotedModel> students);
        public Task<byte[]> GenerateViewStudentListExcelData(List<ViewStudentModal> students);
        public Task<byte[]> GenerateStudentNotPromotedListPdf(List<StudentNotPromotedModel> students);
        public Task<byte[]> GenerateStudentInvoicePrintPdf(List<InvoiceDetailsResponse> students);
        public Task<byte[]> GenerateAllStudentInvoicePrintPdf(List<StudentDuesModel> students);
        public Task<byte[]> GenerateAllStudentDuesChallanExcelData(List<StudentDuesModel> students);
        public Task<byte[]> GenerateRegistrationReceiptExcel(List<RegistrationReceiptResponse> students);
        public Task<byte[]> GenerateStudentReceiptToPdfData(List<RegistrationReceiptResponse> students);
        public Task<byte[]> GenerateStudentPdf(RegistrationReceiptResponse students);
        public Task<byte[]> GenerateAdmitChildReceiptPdf(AdmitChildReceiptPrintModel receipt);
        public Task<byte[]> GenerateParentFormatReceiptPdf(ParentFormatReceiptPrintModel receipt);
        // withCopies: School Copy + Parent Copy (print); without: one page (confirmation mail)
        public Task<byte[]> GenerateRefundReceiptPdf(RefundReceiptPrintModel refund, bool withCopies = false);
        public Task<byte[]> GenerateMultiReceiptPdf(List<AdmitChildReceiptPrintModel> receipts);
        public Task<byte[]> GenerateStudentReceiptListPdf(StudentReceiptListPrintRequest request);
        public Task<byte[]> GenerateStudentReceiptListExcel(StudentReceiptListPrintRequest request);
        public Task<byte[]> GenerateCollectionReportExcel(StudentReceiptListPrintRequest request);
        // Collection Report with status: collection, active, advance, refund, cheque bounce, cash in hand
        public Task<byte[]> GenerateStudentCollectionReportPdf(StudentCollectionReport report);
        public Task<byte[]> GenerateStudentCollectionReportExcel(StudentCollectionReport report);
        public Task<byte[]> GenerateChqCombinePdf(StudentChequeReportRequest request, List<ChqCombineReportResponse> data);
        public Task<byte[]> GenerateChqCombineExcel(StudentChequeReportRequest request, List<ChqCombineReportResponse> data);
        public Task<byte[]> GeneratePrintViewReceiptsPdf(StudentChequeReportRequest request, List<PrintViewStudentReceiptResponse> data);
        public Task<byte[]> GeneratePrintViewReceiptsExcel(StudentChequeReportRequest request, List<PrintViewStudentReceiptResponse> data);
        public Task<byte[]> GeneratePublishingListExcel(List<PublishingListResponse> publishingList);
        public Task<byte[]> GeneratePublishingListPdf(List<PublishingListResponse> publishingList);
        //  public Task<byte[]> GenerateClassList(List<GetSearchedViewStudentModel> model);
        public Task<byte[]> GenerateClassListPdf(ClassListRequest reques);
        public Task<byte[]> StudentBoardRollNoPdf(List<AdmSearchedStudentResponse> reques,bool isBoardRollNo);
        public Task<byte[]> GenerateClassListExcel(ClassListRequest request);
        public Task<byte[]> GenerateStudentBoardRollNoExcel(List<AdmSearchedStudentResponse> students,bool isBoardRollNo);
        public Task<byte[]> GenerateAbscondedStudentExcel(List<GetAbscondedStudentResponse> students);
        public Task<byte[]> GenerateStudentRTEExcel(List<StudentRTEResponse> students);
        public Task<byte[]> GenerateDisabilityStudentExcel(List<DisabilityStudentResponse> students);
        public Task<byte[]> GenerateSiblingListExcel(List<SiblingListResponse> students);
        public Task<byte[]> GenerateStudentBirthdayExcel(List<BirthdayStudentResponse> students);
        public Task<byte[]> GenerateStudentSiblingExcel(List<SiblingListResponse> students);
        Task<byte[]> GenerateStudentReceiptHeadWisePdf(StudentReceiptHeadWiseRequest request, List<StudentReceiptHeadWiseResponse> data);
        Task<byte[]> GenerateStudentReceiptHeadWiseExcel(StudentReceiptHeadWiseRequest request,List<StudentReceiptHeadWiseResponse> data);
        Task<byte[]> GenerateStudentLedgerPdf(List<StudentLedgerResponse> ledger);
        Task<byte[]> GenerateOnlineTransPdf(List<OnlineTransPrintRow> data);
        Task<byte[]> GenerateOnlineTransExcel(List<OnlineTransPrintRow> data);
    }
}
