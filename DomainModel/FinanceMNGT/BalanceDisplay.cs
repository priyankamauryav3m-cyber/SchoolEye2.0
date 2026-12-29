namespace DomainModel.FinanceMNGT
{
    // Student balance on screens and receipts: positive = still to pay ("Balance"),
    // negative = money the school holds for the student, shown as "Advance" without the minus sign.
    public static class BalanceDisplay
    {
        public static string Label(decimal? amount, string balanceLabel = "Balance", string advanceLabel = "Advance") =>
            (amount ?? 0) < 0 ? advanceLabel : balanceLabel;

        public static decimal Amount(decimal? amount) => Math.Abs(amount ?? 0);

        // grid cell under a "Balance" heading: 3000 -> "₹3,000.00", -3000 -> "Advance ₹3,000.00"
        public static string Text(decimal? amount, Func<decimal, string> money) =>
            (amount ?? 0) < 0 ? $"Advance {money(Amount(amount))}" : money(amount ?? 0);
    }
}
