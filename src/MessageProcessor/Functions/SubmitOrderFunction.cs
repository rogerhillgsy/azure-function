using System.Net;
using System.Text.Json;
using Azure.Messaging.ServiceBus;
using MessageProcessor.Models;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Azure.Functions.Worker.Http;

namespace MessageProcessor.Functions;

public sealed class SubmitOrderFunction(ServiceBusSender sender)
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);

    [Function(nameof(SubmitOrder))]
    public async Task<HttpResponseData> SubmitOrder(
        [HttpTrigger(AuthorizationLevel.Anonymous, "post", Route = "orders")] HttpRequestData request,
        CancellationToken cancellationToken)
    {
        OrderMessage? order;
        try
        {
            order = await JsonSerializer.DeserializeAsync<OrderMessage>(
                request.Body, JsonOptions, cancellationToken);
        }
        catch (JsonException)
        {
            return request.CreateResponse(HttpStatusCode.BadRequest);
        }

        if (order is null)
        {
            return request.CreateResponse(HttpStatusCode.BadRequest);
        }

        var message = new ServiceBusMessage(BinaryData.FromObjectAsJson(order, JsonOptions))
        {
            ContentType = "application/json",
        };
        await sender.SendMessageAsync(message, cancellationToken);
        return request.CreateResponse(HttpStatusCode.Accepted);
    }
}
