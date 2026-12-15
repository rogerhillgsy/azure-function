using 'main.bicep'

param workloadName = 'msgproc'
param environmentName = 'dev'
param serviceBusSku = 'Standard'
param maximumInstanceCount = 10
param instanceMemoryMB = 2048
param dataverseUrl = readEnvironmentVariable('DATAVERSE_URL', '')
param apiClientId = readEnvironmentVariable('API_CLIENT_ID', '')
param apiAudience = readEnvironmentVariable('API_AUDIENCE', '')

// Set via the pipeline (DEVELOPER_PRINCIPAL_ID variable) or leave empty
param developerPrincipalId = readEnvironmentVariable('DEVELOPER_PRINCIPAL_ID', '')

param tags = {
  owner: 'platform-team'
}
