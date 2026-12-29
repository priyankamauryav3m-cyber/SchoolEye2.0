using DomainModel.FinanceMNGT;

namespace ServerWebUI.Components.Common
{
    /// <summary>
    /// Next period of one student whose invoice is not generated yet (used to pre-select the period).
    /// Same rules as V3M_FIN_Usp_GenerateStudentInvoiceWithTemplat, which silently skips a period when
    ///  - an active invoice of the same or an overlapping invoice type exists for it, or
    ///  - an active invoice of the same invoice type exists for a later period of the same period type
    ///    (not when the invoice of this period was cancelled: it can be generated again).
    /// </summary>
    public static class NextInvoicePeriod
    {
        private const int WithoutTransport = 1;
        private const int TransportOnly = 2;
        private const int WithTransport = 3;

        /// <param name="periods">periods of the student's period type</param>
        /// <param name="invoices">invoices of the student (StudentFeeInvoice/GetStudentGenerateInvoiceFee)</param>
        /// <param name="invoiceTypeId">invoice type that will be generated</param>
        /// <returns>null when no period is left to generate</returns>
        public static FeeCollectionPeriodConfig? Find(
            IReadOnlyCollection<FeeCollectionPeriodConfig> periods,
            IEnumerable<SearchStudentBalanceDto> invoices,
            int invoiceTypeId)
        {
            var periodIds = periods.Select(x => x.PeriodId).ToHashSet();
            var known = invoices.Where(x => periodIds.Contains(x.PeriodId) && int.TryParse(x.Status, out _)).ToList();
            // status 0 = cancelled, that period can be generated again
            var active = known.Where(x => int.Parse(x.Status!) > 0).ToList();
            var cancelled = known.Where(x => int.Parse(x.Status!) == 0).ToList();

            return periods
                .OrderBy(x => x.PeriodId)
                .FirstOrDefault(p => !active.Any(i =>
                    (i.PeriodId == p.PeriodId && IsOverlapping(i.InvType, invoiceTypeId))
                    || (i.PeriodId > p.PeriodId && i.InvType == invoiceTypeId
                        && !cancelled.Any(c => c.PeriodId == p.PeriodId && IsOverlapping(c.InvType, invoiceTypeId)))));
        }

        // With Transport = all fee heads + transport, so it overlaps the other two
        private static bool IsOverlapping(int existing, int requested) =>
            existing == requested
            || (requested == WithTransport && existing is (WithoutTransport or TransportOnly))
            || (existing == WithTransport && requested is (WithoutTransport or TransportOnly));
    }
}
