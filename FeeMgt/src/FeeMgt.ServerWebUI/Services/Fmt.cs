using System.Globalization;
using FeeMgt.DomainModel.Fee;

namespace FeeMgt.ServerWebUI.Services;

public static class Fmt
{
    private static readonly CultureInfo India = CultureInfo.GetCultureInfo("en-IN");
    public static string Money(decimal v) => "₹" + v.ToString("N2", India);
    public static string Money(decimal? v) => v is null ? "-" : Money(v.Value);
    public static string Short(decimal v) => v >= 10_000_000 ? $"₹{v / 10_000_000:0.##} Cr" : v >= 100_000 ? $"₹{v / 100_000:0.##} L" : v >= 1000 ? $"₹{v / 1000:0.#}k" : $"₹{v:0}";
    public static string Date(DateTime v) => v.ToString("dd-MMM-yyyy", CultureInfo.InvariantCulture);
    public static string Date(DateTime? v) => v is null ? "-" : Date(v.Value);
    public static string DateTime(DateTime v) => v.ToLocalTime().ToString("dd-MMM-yyyy HH:mm", CultureInfo.InvariantCulture);
    public static string Month(int m) => FeeLookups.Month(m);
    public static string Pretty(string? code) => string.IsNullOrEmpty(code) ? "" : CultureInfo.InvariantCulture.TextInfo.ToTitleCase(code.Replace('_', ' ').ToLowerInvariant());
    public static string Q(string? v) => Uri.EscapeDataString(v ?? string.Empty);
}
