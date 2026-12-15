param location string
param apimName string
param apiIdentityId string
param apiIdentityClientId string
param functionAppHostName string
param tenantId string
param apiClientId string
param apiAudience string
param publisherEmail string
param publisherName string
param skuName string
param tags object

resource apim 'Microsoft.ApiManagement/service@2022-08-01' = {
  name: apimName
  location: location
  tags: tags
  sku: {
    name: skuName
    capacity: skuName == 'Consumption' ? 0 : 1
  }
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${apiIdentityId}': {}
    }
  }
  properties: {
    publisherEmail: publisherEmail
    publisherName: publisherName
  }
}

resource ordersApi 'Microsoft.ApiManagement/service/apis@2022-08-01' = {
  parent: apim
  name: 'orders'
  properties: {
    displayName: 'Orders'
    path: 'orders'
    protocols: [
      'https'
    ]
    subscriptionRequired: false
    serviceUrl: 'https://${functionAppHostName}'
  }
}

resource submitOrderOperation 'Microsoft.ApiManagement/service/apis/operations@2022-08-01' = {
  parent: ordersApi
  name: 'submit-order'
  properties: {
    displayName: 'Submit order'
    method: 'POST'
    urlTemplate: '/'
    responses: [
      {
        statusCode: 202
        description: 'Order accepted for processing.'
      }
    ]
  }
}

resource ordersApiPolicy 'Microsoft.ApiManagement/service/apis/policies@2022-08-01' = {
  parent: ordersApi
  name: 'policy'
  properties: {
    format: 'rawxml'
    value: replace(
      replace(
        replace(
          replace(
            replace('''
      <policies>
        <inbound>
          <base />
          <validate-jwt header-name="Authorization" failed-validation-httpcode="401" failed-validation-error-message="Unauthorized" require-scheme="Bearer">
            <openid-config url="__LOGIN_ENDPOINT____TENANT_ID__/v2.0/.well-known/openid-configuration" />
            <audiences>
              <audience>__API_AUDIENCE__</audience>
              <audience>__API_CLIENT_ID__</audience>
            </audiences>
            <issuers>
              <issuer>__LOGIN_ENDPOINT____TENANT_ID__/v2.0</issuer>
            </issuers>
          </validate-jwt>
          <authentication-managed-identity resource="__API_AUDIENCE__" client-id="__API_IDENTITY_CLIENT_ID__" />
          <rewrite-uri template="/api/orders" />
        </inbound>
        <backend>
          <base />
        </backend>
        <outbound>
          <base />
        </outbound>
        <on-error>
          <base />
        </on-error>
      </policies>
            ''', '__LOGIN_ENDPOINT__', environment().authentication.loginEndpoint),
            '__TENANT_ID__', tenantId),
          '__API_AUDIENCE__', apiAudience),
        '__API_CLIENT_ID__', apiClientId),
      '__API_IDENTITY_CLIENT_ID__', apiIdentityClientId)
  }
}

output gatewayUrl string = apim.properties.gatewayUrl
output ordersApiUrl string = '${apim.properties.gatewayUrl}/orders'
