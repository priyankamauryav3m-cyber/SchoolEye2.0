namespace DomainModel.FinanceMNGT
{
    // Receipt cancel / edit, last step: no matching fee head and no advance has the money, so the user selects the paid
    // fee heads it is reduced from (screen CommonPages/RemovePaidAmount.razor). Code / Result -10, nothing is saved yet.

    // paid fee head line that can be reduced (V3M_FIN_FnReceivedDues)
    public class ReceiptPaidLine : FeeCollectionDuesNew
    {
        public long InvoiceId { get; set; }
        public string? InvoiceNo { get; set; }
    }

    // answer of StudentFeeReceipt/CancelStudentReceipt and EditStudentReceipt; PaidLines only with -10
    public class ReceiptCancelResult : CancelStudentReceiptResponse
    {
        public List<ReceiptPaidLine> PaidLines { get; set; } = new();
    }

    public class ReceiptEditResult : EditStudentReceiptResponse
    {
        public List<ReceiptPaidLine> PaidLines { get; set; } = new();
    }

    // what the screen is opened with. Amount = total that has to be reduced
    public class PaidAmountSelection : ReceiptReverseSelection
    {
        public long SessionId { get; set; }
        public long StudentId { get; set; }
        public List<ReceiptPaidLine> PaidLines { get; set; } = new();
    }
}
