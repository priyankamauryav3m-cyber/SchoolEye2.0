using FeeMgt.ApplicationInterface;
using FeeMgt.DomainModel.Common;
using FeeMgt.Infrastructure;
using FeeMgt.ServerWebAPI.Infrastructure;
using Microsoft.AspNetCore.Authentication.BearerToken;
using Microsoft.AspNetCore.Diagnostics;
using Microsoft.AspNetCore.Mvc;

var builder = WebApplication.CreateBuilder(args);

// ASSUMPTION: ASP.NET Core's built-in bearer tokens stand in for SchoolEye's JWT issuer.
// To use the existing JWT, replace AddBearerToken with AddJwtBearer; controllers only read the claims
// sub/name/role/grp/brn/ses, so nothing else changes.
builder.Services.AddAuthentication(BearerTokenDefaults.AuthenticationScheme)
    .AddBearerToken(BearerTokenDefaults.AuthenticationScheme, o =>
        o.BearerTokenExpiration = TimeSpan.FromMinutes(builder.Configuration.GetValue("Auth:TokenLifetimeMinutes", 480)));
builder.Services.AddAuthorization();

builder.Services.AddHttpContextAccessor();
builder.Services.AddScoped<ICurrentUser, HttpCurrentUser>();
builder.Services.AddFeeMgtInfrastructure();

builder.Services.AddControllers().ConfigureApiBehaviorOptions(o =>
{
    // Validation failures use the same envelope as every other response.
    o.InvalidModelStateResponseFactory = ctx =>
    {
        var errors = ctx.ModelState.Where(kv => kv.Value?.Errors.Count > 0)
            .SelectMany(kv => kv.Value!.Errors.Select(e => string.IsNullOrEmpty(e.ErrorMessage) ? $"{kv.Key} is invalid" : e.ErrorMessage)).ToList();
        return new BadRequestObjectResult(ApiResponse<object>.Fail("Please correct the highlighted fields.", 1, errors));
    };
});

builder.Services.AddCors(o => o.AddPolicy("ui", p => p
    .WithOrigins(builder.Configuration.GetSection("Cors:AllowedOrigins").Get<string[]>() ?? Array.Empty<string>())
    .AllowAnyHeader().AllowAnyMethod()));

builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen();

var app = builder.Build();

app.UseExceptionHandler(errorApp => errorApp.Run(async ctx =>
{
    var ex = ctx.Features.Get<IExceptionHandlerFeature>()?.Error;
    var unauthorized = ex is UnauthorizedAccessException;
    ctx.Response.StatusCode = unauthorized ? StatusCodes.Status401Unauthorized : StatusCodes.Status500InternalServerError;
    if (!unauthorized) app.Logger.LogError(ex, "Unhandled error on {Path}", ctx.Request.Path);
    await ctx.Response.WriteAsJsonAsync(ApiResponse<object>.Fail(unauthorized ? "Please sign in again." : "Something went wrong. Nothing was saved.", 2));
}));

if (app.Environment.IsDevelopment())
{
    app.UseSwagger();
    app.UseSwaggerUI();
}

app.UseHttpsRedirection();
app.UseCors("ui");
app.UseAuthentication();
app.UseAuthorization();
app.MapControllers();
app.Run();
