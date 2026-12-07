using ApplicationInterface.OnlinePayment;
using ApplicationInterface.SchoolAdmin;
using DomainModel.PaymentGateway;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using System.Text;

namespace ServerWebAPI.PaymentGateway.Controllers
{
    [ApiController]
    [Route("api/PhonePe")]
    [ApiExplorerSettings(GroupName = "Admission")]
    [AllowAnonymous]
    public class PhonePeWebhookController : ControllerBase
    {
        private const int MaxBodyBytes = 64 * 1024;

        private readonly ISummerActivityRegistration _summerActivity;
        private readonly IOptionalFeePayment _optionalFee;
        private readonly ILogger<PhonePeWebhookController> _logger;

        public PhonePeWebhookController(ISummerActivityRegistration summerActivity, IOptionalFeePayment optionalFee, ILogger<PhonePeWebhookController> logger)
        {
            _summerActivity = summerActivity;
            _optionalFee = optionalFee;
            _logger = logger;
        }

        [HttpPost("Webhook")]
        [RequestSizeLimit(MaxBodyBytes)]
        public async Task<IActionResult> Webhook()
        {
            try
            {
                string body;
                using (StreamReader reader = new StreamReader(Request.Body, Encoding.UTF8))
                {
                    body = await reader.ReadToEndAsync();
                }

                if (string.IsNullOrWhiteSpace(body))
                {
                    return BadRequest();
                }

                string gateway = PaymentGatewayName.PhonePe;
                string authorization = Request.Headers.Authorization.ToString();

                bool accepted = await _summerActivity.HandleGatewayWebhookAsync(gateway, authorization, body);
                if (!accepted)
                {
                    accepted = await _optionalFee.HandleGatewayWebhookAsync(gateway, authorization, body);
                }

                if (!accepted)
                {
                    _logger.LogWarning("PhonePe webhook rejected");
                    return Unauthorized();
                }
                return Ok();
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "PhonePe webhook failed");
                return StatusCode(StatusCodes.Status500InternalServerError);
            }
        }
    }
}
