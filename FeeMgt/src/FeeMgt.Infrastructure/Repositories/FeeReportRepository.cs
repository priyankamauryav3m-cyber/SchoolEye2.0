using System.Data;
using Dapper;
using FeeMgt.ApplicationInterface;
using FeeMgt.DomainModel.Common;
using FeeMgt.DomainModel.Fee;
using FeeMgt.Infrastructure.Data;

namespace FeeMgt.Infrastructure.Repositories;

/// <summary>Date-range fee position report: dbo.Usp_FEE_GetFeePositionReport (script 12).</summary>
public sealed class FeeReportRepository : IFeeReportRepository
{
    private readonly ProcRunner _db;
    public FeeReportRepository(ProcRunner db) => _db = db;

    public async Task<FeePositionReportDto> GetFeePositionAsync(TenantContext t, FeePositionFilter f)
    {
        using var cn = _db.Open();
        using var g = await cn.QueryMultipleAsync("dbo.Usp_FEE_GetFeePositionReport", new
        {
            t.GroupCode, t.BranchCode, t.SessionFor,
            FromDate = f.From.Date, ToDate = f.To.Date,
            f.StudentNo, f.ClassCode, f.Section, f.StudentStatus, f.HeadId
        }, commandType: CommandType.StoredProcedure, commandTimeout: 300);

        return new FeePositionReportDto
        {
            Filter = f,
            SessionFor = t.SessionFor,
            Students = (await g.ReadAsync<FeePositionStudent>()).AsList(),
            Cells = (await g.ReadAsync<FeePositionHeadCell>()).AsList(),
            Summaries = (await g.ReadAsync<FeePositionSummary>()).AsList(),
            Transactions = (await g.ReadAsync<FeePositionTxn>()).AsList(),
            Classes = (await g.ReadAsync<ClassSectionItem>()).AsList(),
            Heads = (await g.ReadAsync<FeeHeadDto>()).AsList()
        };
    }
}
