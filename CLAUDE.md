# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

Run from the repo root (SDK pinned by `global.json`, .NET 10):

```bash
dotnet build MessageProcessor.slnx
dotnet test MessageProcessor.slnx
dotnet test MessageProcessor.slnx --filter "FullyQualifiedName~OrderHandlerTests"          # one class
dotnet test MessageProcessor.slnx --filter "FullyQualifiedName~OrderHandlerTests.Valid_order_is_processed"  # one test

# Bicep lint/build (same checks as CI)
az bicep lint --file infra/main.bicep
az bicep build --file infra/main.bicep --stdout > /dev/null
az bicep build-params --file infra/main.dev.bicepparam --stdout > /dev/null
```

Run locally: copy `src/MessageProcessor/local.settings.example.json` to `local.settings.json`, set `ServiceBusConnection__fullyQualifiedNamespace` and `Dataverse__Url`, `az login`, start `azurite`, then `func start` in `src/MessageProcessor`. Local HTTP endpoint is `POST http://localhost:7071/api/orders` (no Entra auth locally).

## Architecture

.NET 10 isolated-worker Azure Function. Request flow:

`client → APIM (validates Entra token) → SubmitOrderFunction (HTTP, POST /orders) → Service Bus queue → ProcessOrderFunction → OrderHandler → Dataverse`

- `Program.cs` is the composition root: registers a single `DefaultAzureCredential` (pinned to the user-assigned identity via `ServiceBusConnection:clientId`) that is reused for the `ServiceBusSender` and the Dataverse `ServiceClient`. `Dataverse:Url` is validated at startup (must be absolute HTTPS).
- `SubmitOrderFunction` is `AuthorizationLevel.Anonymous` on purpose — auth is enforced outside the code by App Service Authentication on the Function App (only APIM's managed identity is allowed) and by APIM token validation (`infra/modules/apim.bicep`, `functionapp.bicep`).
- `ProcessOrderFunction` runs with `autoCompleteMessages: false` (set in both the trigger attribute and `host.json`) and settles messages itself. The contract with `OrderHandler`:
  - throw `InvalidOrderException` → dead-lettered (`ValidationFailed`), never retried
  - throw anything else → message abandoned and retried until the queue's max delivery count (10), then dead-lettered by Service Bus
  - invalid/empty JSON → dead-lettered (`InvalidJson` / `EmptyBody`)
- `OrderHandler` must stay free of Functions/Service Bus types so it can be unit tested directly. Dataverse access goes through `IContactService` (`DataverseContactService`, uses the Dataverse SDK `IOrganizationServiceAsync2`). The actual order processing is still a `TODO`.
- JSON uses `JsonSerializerDefaults.Web` (camelCase) on both the send and receive side.

### Identity / no secrets

Nothing uses connection strings, SAS keys or shared keys — Storage, Service Bus and App Insights have local auth disabled. Service Bus is an identity-based connection named `ServiceBusConnection` (configured via `ServiceBusConnection__*` app settings). Don't introduce connection strings or keys; add RBAC role assignments in Bicep instead.

### Infrastructure & deployment

- `infra/main.bicep` (resource-group scope) wires modules in `infra/modules/`: monitoring, storage, servicebus, functionapp, apim. Role assignments for the function identity are created before the function app starts.
- Per-environment params in `infra/main.<env>.bicepparam`; secrets-free values (`DATAVERSE_URL`, `API_CLIENT_ID`, `API_AUDIENCE`, `DEVELOPER_PRINCIPAL_ID`) come from env vars via `readEnvironmentVariable`, populated from GitHub environment variables in CI.
- `.github/workflows/ci-cd.yml`: PR → build/test, Bicep lint, what-if against dev. Push to `main` → deploy dev → (approval) prod via reusable `deploy.yml`. The package is built once and published with `include-hidden-files: true` (the isolated worker needs `.azurefunctions/`). Azure login is GitHub OIDC.
- `scripts/bootstrap-azure.sh <env> <owner>/<repo> <location>` is the one-off per-environment setup (resource group, OIDC app registration, RBAC, GitHub variables).
- Adding an environment: new `main.<env>.bicepparam`, run the bootstrap script, add a `deploy-<env>` job.

### Tests

xUnit + FakeXrmEasy (v9) for Dataverse. Build an in-memory context with `FakeXrmContextFactory.Create()` and seed entities with `context.Initialize(...)`. FakeXrmEasy is RPL-1.5 licensed (non-commercial license set in the factory).
