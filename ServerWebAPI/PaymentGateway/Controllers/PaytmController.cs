using ApplicationInterface.Common;
using ApplicationInterface.OnlinePayment;
using ApplicationInterface.SchoolAdmin;
using DomainModel.PaymentGateway;
using Infrastructure.PaymentGateway;
using Infrastructure.PaymentGateway.Paytm;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using System.Net;
using System.Text;

namespace ServerWebAPI.PaymentGateway.Controllers
{
    [ApiController]
    [Route("api/Paytm")]
    [ApiExplorerSettings(GroupName = "Admission")]
    [AllowAnonymous]
    public class PaytmController : ControllerBase
    {
        private const int MaxBodyBytes = 64 * 1024;

        private readonly ISummerActivityRegistration _summerActivity;
        private readonly IOptionalFeePayment _optionalFee;
        private readonly ISecureKeyService _secureKey;
        private readonly PaymentGatewayOptions _options;
        private readonly ILogger<PaytmController> _logger;

        public PaytmController(ISummerActivityRegistration summerActivity, IOptionalFeePayment optionalFee, ISecureKeyService secureKey,
            IConfiguration configuration, ILogger<PaytmController> logger)
        {
            _summerActivity = summerActivity;
            _optionalFee = optionalFee;
            _secureKey = secureKey;
            _options = PaymentGatewayServiceBase.ReadOptions(configuration, PaymentGatewayName.Paytm);
            _logger = logger;
        }

        [HttpGet("Checkout")]
        public IActionResult Checkout([FromQuery] string? mid, [FromQuery] string? orderId)
        {
            if (!PaytmService.IsValidOrderId(mid) || !PaytmService.IsValidOrderId(orderId)
                || !Uri.TryCreate(_options.BaseUrl, UriKind.Absolute, out var host) || host.Scheme != Uri.UriSchemeHttps)
                return Page("Payment link is not valid", "Please go back and start the payment again.", null);

            var action = $"{_options.BaseUrl.TrimEnd('/')}/theia/api/v1/showPaymentPage?mid={Uri.EscapeDataString(mid!)}&orderId={Uri.EscapeDataString(orderId!)}";
            var form = $$"""
                <form name="paytm" method="post" action="{{H(action)}}">
                  <input type="hidden" name="mid" value="{{H(mid)}}" />
                  <input type="hidden" name="orderId" value="{{H(orderId)}}" />
                  <input type="hidden" name="txnToken" id="txnToken" value="" />
                </form>
                <script>
                  (function () {
                    window.addEventListener('pageshow', function (e) { if (e.persisted) history.back(); });
                    var m = /[#&]t=([A-Za-z0-9_\-]{10,200})(&|$)/.exec(location.hash);
                    if (!m) {
                      if (history.length > 1) { history.back(); return; }
                      document.getElementById('msg').textContent = 'Payment link is not valid. Please go back and start the payment again.';
                      return;
                    }
                    history.replaceState(null, '', location.pathname + location.search);
                    document.getElementById('txnToken').value = m[1];
                    document.forms.paytm.submit();
                  })();
                </script>
                """;
            return Page("Opening Paytm", "Taking you to the secure Paytm payment page. Please do not refresh or close this page.", form);
        }

        [HttpPost("Callback")]
        [RequestSizeLimit(MaxBodyBytes)]
        [IgnoreAntiforgeryToken]
        public async Task<IActionResult> Callback([FromQuery] string? r)
        {
            try
            {
                string body;
                using (var reader = new StreamReader(Request.Body, Encoding.UTF8))
                    body = await reader.ReadToEndAsync();

                if (!string.IsNullOrWhiteSpace(body))
                {
                    var ok = await _optionalFee.HandleGatewayWebhookAsync(PaymentGatewayName.Paytm, null, body)
                             || await _summerActivity.HandleGatewayWebhookAsync(PaymentGatewayName.Paytm, null, body);
                    if (!ok)
                        _logger.LogWarning("Paytm callback was not accepted");
                }
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Paytm callback failed");
            }

            var parts = _secureKey.Unprotect(r, 2);
            if (parts != null && parts[0] == PaymentGatewayName.PaytmReturnKeyTag
                && Uri.TryCreate(parts[1], UriKind.Absolute, out var back) && (back.Scheme == Uri.UriSchemeHttps || back.Scheme == Uri.UriSchemeHttp))
                return Redirect(back.ToString());

            return Page("Payment submitted", "Please go back to the school payment page to see the payment status. Please do not pay again.", null);
        }

        private ContentResult Page(string title, string message, string? extra)
        {
            Response.Headers.CacheControl = "no-store";
            Response.Headers["Referrer-Policy"] = "no-referrer";
            var html = $$"""
                <!DOCTYPE html>
                <html lang="en"><head><meta charset="utf-8" /><meta name="viewport" content="width=device-width, initial-scale=1" />
                <title>{{H(title)}}</title>
                <style>body{font-family:Segoe UI,Arial,sans-serif;background:#f4f6fb;color:#1f2937;display:flex;min-height:100vh;align-items:center;justify-content:center;margin:0}
                .box{background:#fff;border-radius:12px;box-shadow:0 6px 24px rgba(0,0,0,.08);padding:32px;max-width:420px;text-align:center}h2{margin:0 0 8px}p{color:#6b7280;margin:0}</style>
                </head><body><div class="box"><h2>{{H(title)}}</h2><p id="msg">{{H(message)}}</p></div>{{extra}}</body></html>
                """;
            return Content(html, "text/html; charset=utf-8");
        }

        private static string H(string? value) => WebUtility.HtmlEncode(value ?? "");
    }
}
