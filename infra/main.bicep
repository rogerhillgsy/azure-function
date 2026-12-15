targetScope = 'resourceGroup'

@description('Short workload name used in resource names.')
@minLength(2)
@maxLength(10)
param workloadName string

@description('Environment name, e.g. dev, test, prod.')
@allowed([ 'dev', 'test', 'prod' ])
param environmentName string

param location string = resourceGroup().location

@description('Name of the queue the function listens to.')
param queueName string = 'orders'

@description('HTTPS base URL of the Dataverse environment.')
param dataverseUrl string

@description('Service Bus SKU. Standard is needed for topics; Premium for VNet integration / large messages.')
@allowed([ 'Basic', 'Standard', 'Premium' ])
param serviceBusSku string = 'Standard'

@description('Upper bound on Flex Consumption instances.')
@minValue(1)
@maxValue(1000)
param maximumInstanceCount int = 40

@description('Memory per Flex Consumption instance (MB).')
@allowed([ 512, 2048, 4096 ])
param instanceMemoryMB int = 2048

@description('Optional object ID of a user or group to grant Service Bus send/receive (handy for local debugging). Leave empty to skip.')
param developerPrincipalId string = ''

@description('Client ID of the Entra application registration representing the Orders API.')
param apiClientId string

@description('Audience URI configured on the Entra application registration representing the Orders API.')
param apiAudience string

@description('APIM publisher email address.')
param apimPublisherEmail string = 'platform-team@example.com'

@description('APIM publisher display name.')
param apimPublisherName string = 'Platform Team'

@description('APIM SKU. Consumption is suitable for low-volume deployments; use Developer for non-production dedicated capacity.')
@allowed([ 'Consumption', 'Developer' ])
param apimSkuName string = 'Consumption'

param tags object = {}

var suffix = uniqueString(resourceGroup().id, workloadName, environmentName)
var baseName = toLower('${workloadName}-${environmentName}')
var allTags = union(tags, {
  workload: workloadName
  environment: environmentName
})

var names = {
  identity: 'id-${baseName}'
  apimIdentity: 'id-apim-${baseName}'
  logAnalytics: 'log-${baseName}'
  appInsights: 'appi-${baseName}'
  storage: take(toLower('st${replace(workloadName, '-', '')}${environmentName}${suffix}'), 24)
  serviceBus: 'sb-${baseName}-${suffix}'
  plan: 'asp-${baseName}'
  functionApp: 'func-${baseName}-${suffix}'
  apim: 'apim-${baseName}-${suffix}'
}

var deploymentContainerName = 'app-package-${take(names.functionApp, 32)}'

resource identity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: names.identity
  location: location
  tags: allTags
}

resource apimIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: names.apimIdentity
  location: location
  tags: allTags
}

module monitoring 'modules/monitoring.bicep' = {
  name: 'monitoring'
  params: {
    location: location
    logAnalyticsName: names.logAnalytics
    appInsightsName: names.appInsights
    tags: allTags
    publisherPrincipalId: identity.properties.principalId
  }
}

module storage 'modules/storage.bicep' = {
  name: 'storage'
  params: {
    location: location
    storageAccountName: names.storage
    deploymentContainerName: deploymentContainerName
    tags: allTags
    functionPrincipalId: identity.properties.principalId
  }
}

module serviceBus 'modules/servicebus.bicep' = {
  name: 'servicebus'
  params: {
    location: location
    namespaceName: names.serviceBus
    sku: serviceBusSku
    queueName: queueName
    tags: allTags
    receiverPrincipalId: identity.properties.principalId
    senderPrincipalId: identity.properties.principalId
    developerPrincipalId: developerPrincipalId
  }
}

module functionApp 'modules/functionapp.bicep' = {
  name: 'functionapp'
  params: {
    location: location
    planName: names.plan
    functionAppName: names.functionApp
    tags: allTags
    identityId: identity.id
    identityClientId: identity.properties.clientId
    storageAccountName: storage.outputs.name
    deploymentContainerUrl: '${storage.outputs.blobEndpoint}${deploymentContainerName}'
    appInsightsConnectionString: monitoring.outputs.connectionString
    serviceBusFqdn: serviceBus.outputs.fullyQualifiedNamespace
    queueName: queueName
    dataverseUrl: dataverseUrl
    maximumInstanceCount: maximumInstanceCount
    instanceMemoryMB: instanceMemoryMB
    tenantId: tenant().tenantId
    apiClientId: apiClientId
    apiAudience: apiAudience
    apimIdentityClientId: apimIdentity.properties.clientId
  }
  // The outputs consumed above create implicit dependencies on the storage, Service Bus and monitoring
  // modules, so their role assignments exist before the function host first starts.
}

module apim 'modules/apim.bicep' = {
  name: 'apim'
  params: {
    location: location
    apimName: names.apim
    apiIdentityId: apimIdentity.id
    apiIdentityClientId: apimIdentity.properties.clientId
    functionAppHostName: functionApp.outputs.defaultHostName
    tenantId: tenant().tenantId
    apiClientId: apiClientId
    apiAudience: apiAudience
    publisherEmail: apimPublisherEmail
    publisherName: apimPublisherName
    skuName: apimSkuName
    tags: allTags
  }
}

output functionAppName string = functionApp.outputs.name
output functionAppHostName string = functionApp.outputs.defaultHostName
output serviceBusNamespace string = serviceBus.outputs.fullyQualifiedNamespace
output queueName string = queueName
output apimGatewayUrl string = apim.outputs.gatewayUrl
output ordersApiUrl string = apim.outputs.ordersApiUrl
output apimIdentityPrincipalId string = apimIdentity.properties.principalId
