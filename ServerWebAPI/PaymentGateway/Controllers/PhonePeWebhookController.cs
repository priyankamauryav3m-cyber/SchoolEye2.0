using ApplicationInterface.SchoolAdmin;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using System.Text;

namespace ServerWebAPI.PaymentGateway.Controllers
{
    // PhonePe server -> this api (set in the PhonePe dashboard: <API url>/api/PhonePe/Webhook).
    // Checked with the webhook username / password of the branch (Authorization = SHA256("username:password")),
    // and the payment is confirmed again with PhonePe's status api before it is saved.
    [ApiController]
    [Route("api/PhonePe")]
    [ApiExplorerSettings(GroupName = "Admission")]
    [AllowAnonymous]
    public class PhonePeWebhookController : ControllerBase
    {
        private const int MaxBodyBytes = 64 * 1024;

        private readonly ISummerActivityRegistration _summerActivity;
        private readonly ILogger<PhonePeWebhookController> _logger;

        public PhonePeWebhookController(ISummerActivityRegistration summerActivity, ILogger<PhonePeWebhookController> logger)
        {
            _summerActivity = summerActivity;
            _logger = logger;
        }

        [HttpPost("Webhook")]
        [RequestSizeLimit(MaxBodyBytes)]
        public async Task<IActionResult> Webhook()
        {
            try
            {
                string body;
                using (var reader = new StreamReader(Request.Body, Encoding.UTF8))
                    body = await reader.ReadToEndAsync();

                if (string.IsNullOrWhiteSpace(body))
                    return BadRequest();

                var ok = await _summerActivity.HandlePhonePeWebhookAsync(Request.Headers.Authorization.ToString(), body);
                if (!ok)
                {
                    _logger.LogWarning("PhonePe webhook rejected");
                    return Unauthorized();
                }
                return Ok();
            }
            catch (Exception ex)
            {
                // 500 -> PhonePe sends the webhook again later
                _logger.LogError(ex, "PhonePe webhook failed");
                return StatusCode(StatusCodes.Status500InternalServerError);
            }
        }
    }
}
