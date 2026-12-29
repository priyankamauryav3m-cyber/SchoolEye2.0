using FeeMgt.ApplicationInterface;
using FeeMgt.DomainModel.Common;
using FeeMgt.DomainModel.Fee;
using Microsoft.AspNetCore.Mvc;

namespace FeeMgt.ServerWebAPI.Controllers;

/// <summary>Date-range fee position report (Opening / Dues / Received / Closing / Advance) and its Excel export.</summary>
[Route("api/reports")]
public sealed class FeeReportsController : FeeControllerBase
{
    private readonly IFeePositionReportService _svc;
    public FeeReportsController(IFeePositionReportService svc) => _svc = svc;

    [HttpGet("fee-position")]
    public async Task<ActionResult<ApiResponse<FeePositionReportDto>>> FeePosition([FromQuery] FeePositionFilter filter)
    {
        try { return OkData(await _svc.GetAsync(filter)); }
        catch (ArgumentException ex) { return UnprocessableEntity(ApiResponse<FeePositionReportDto>.Fail(ex.Message)); }
    }

    /// <summary>Returns the .xlsx file (ClosedXML) for the same filter.</summary>
    [HttpGet("fee-position/export")]
    public async Task<IActionResult> Export([FromQuery] FeePositionFilter filter)
    {
        try
        {
            var (content, fileName) = await _svc.ExportAsync(filter);
            return File(content, "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", fileName);
        }
        catch (ArgumentException ex) { return UnprocessableEntity(ApiResponse<string>.Fail(ex.Message)); }
    }
}
