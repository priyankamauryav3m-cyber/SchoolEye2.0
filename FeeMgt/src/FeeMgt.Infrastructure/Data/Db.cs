using System.Data;
using Dapper;
using FeeMgt.DomainModel.Common;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;

namespace FeeMgt.Infrastructure.Data;

public interface IDbConnectionFactory
{
    IDbConnection Create();
}

public sealed class SqlConnectionFactory : IDbConnectionFactory
{
    private readonly string _connectionString;
    public SqlConnectionFactory(IConfiguration configuration) =>
        _connectionString = configuration.GetConnectionString("SchoolEyeDb")
            ?? throw new InvalidOperationException("Connection string 'SchoolEyeDb' is missing.");
    public IDbConnection Create() => new SqlConnection(_connectionString);
}

/// <summary>Runs posting procedures that follow the @ResultCode / @Message output convention.</summary>
public sealed class ProcRunner
{
    private readonly IDbConnectionFactory _factory;
    private readonly ILogger<ProcRunner> _log;
    public ProcRunner(IDbConnectionFactory factory, ILogger<ProcRunner> log) { _factory = factory; _log = log; }

    public IDbConnection Open() => _factory.Create();

    /// <param name="docIdParam">Name of the BIGINT output that carries the new document id (e.g. "@ChallanId").</param>
    /// <param name="docNoParam">Name of the VARCHAR output that carries the document number.</param>
    /// <param name="hasEvent">True when the procedure has a @FinancialEventId output.</param>
    public async Task<PostingResult> PostAsync(string proc, DynamicParameters p, string? docIdParam = null, string? docNoParam = null,
        bool hasEvent = true, bool hasAdvance = false)
    {
        p.Add("@ResultCode", dbType: DbType.Int32, direction: ParameterDirection.Output);
        p.Add("@Message", dbType: DbType.String, size: 1000, direction: ParameterDirection.Output);
        if (hasEvent) p.Add("@FinancialEventId", dbType: DbType.Int64, direction: ParameterDirection.Output);
        if (docIdParam is not null) p.Add(docIdParam, dbType: DbType.Int64, direction: ParameterDirection.Output);
        if (docNoParam is not null) p.Add(docNoParam, dbType: DbType.String, size: 30, direction: ParameterDirection.Output);
        if (hasAdvance) p.Add("@AdvanceCreated", dbType: DbType.Decimal, precision: 12, scale: 2, direction: ParameterDirection.Output);
        try
        {
            using var cn = _factory.Create();
            await cn.ExecuteAsync(proc, p, commandType: CommandType.StoredProcedure, commandTimeout: 120);
            return new PostingResult
            {
                ResultCode = p.Get<int?>("@ResultCode") ?? 2,
                Message = p.Get<string?>("@Message") ?? "No result returned.",
                FinancialEventId = hasEvent ? p.Get<long?>("@FinancialEventId") : null,
                DocumentId = docIdParam is null ? null : p.Get<long?>(docIdParam),
                DocumentNo = docNoParam is null ? null : p.Get<string?>(docNoParam),
                AdvanceCreated = hasAdvance ? p.Get<decimal?>("@AdvanceCreated") : null
            };
        }
        catch (SqlException ex)
        {
            _log.LogError(ex, "Posting procedure {Proc} failed", proc);
            return new PostingResult { ResultCode = 2, Message = "The database could not complete the posting. Nothing was saved; please retry or contact support." };
        }
    }

    public async Task<List<T>> ListAsync<T>(string proc, object param)
    {
        using var cn = _factory.Create();
        return (await cn.QueryAsync<T>(proc, param, commandType: CommandType.StoredProcedure, commandTimeout: 120)).AsList();
    }
}
