using FeeMgt.ApplicationInterface;
using FeeMgt.Infrastructure.Data;
using FeeMgt.Infrastructure.Repositories;
using FeeMgt.Infrastructure.Services;
using Microsoft.Extensions.DependencyInjection;

namespace FeeMgt.Infrastructure;

public static class DependencyInjection
{
    public static IServiceCollection AddFeeMgtInfrastructure(this IServiceCollection services)
    {
        services.AddSingleton<IDbConnectionFactory, SqlConnectionFactory>();
        services.AddScoped<ProcRunner>();

        services.AddScoped<IMasterRepository, MasterRepository>();
        services.AddScoped<IStudentRepository, StudentRepository>();
        services.AddScoped<IChallanRepository, ChallanRepository>();
        services.AddScoped<IReceiptRepository, ReceiptRepository>();
        services.AddScoped<IAdvanceRepository, AdvanceRepository>();
        services.AddScoped<IRefundRepository, RefundRepository>();
        services.AddScoped<IApprovalRepository, ApprovalRepository>();
        services.AddScoped<ILedgerRepository, LedgerRepository>();
        services.AddScoped<ISettlementRepository, SettlementRepository>();
        services.AddScoped<IFeeReportRepository, FeeReportRepository>();

        services.AddSingleton<IAuthService, AuthService>();
        services.AddScoped<IStudentService, StudentService>();
        services.AddScoped<IApprovalService, ApprovalService>();
        services.AddScoped<IChallanService, ChallanService>();
        services.AddScoped<IReceiptService, ReceiptService>();
        services.AddScoped<IAdvanceService, AdvanceService>();
        services.AddScoped<IRefundService, RefundService>();
        services.AddScoped<IReportService, ReportService>();
        services.AddScoped<ISettlementService, SettlementService>();
        services.AddScoped<IFeePositionReportService, FeePositionReportService>();
        return services;
    }
}
