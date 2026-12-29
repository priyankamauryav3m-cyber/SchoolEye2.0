using FeeMgt.DomainModel.Common;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace FeeMgt.ServerWebAPI.Controllers;

[ApiController]
[Authorize]
[Route("api/[controller]")]
public abstract class FeeControllerBase : ControllerBase
{
    protected ActionResult<ApiResponse<T>> OkData<T>(T data, string message = "OK") => Ok(ApiResponse<T>.Ok(data, message));

    protected ActionResult<ApiResponse<T>> NotFoundData<T>(string message) => NotFound(ApiResponse<T>.Fail(message));

    /// <summary>0 -> 200, 1 (business rule) -> 422, 2 (system) -> 500. The envelope always carries the message.</summary>
    protected ActionResult<ApiResponse<PostingResult>> Posted(PostingResult r)
    {
        var body = new ApiResponse<PostingResult> { Success = r.Success, ResultCode = r.ResultCode, Message = r.Message, Data = r };
        return r.ResultCode switch
        {
            0 => Ok(body),
            1 => UnprocessableEntity(body),
            _ => StatusCode(StatusCodes.Status500InternalServerError, body)
        };
    }
}
