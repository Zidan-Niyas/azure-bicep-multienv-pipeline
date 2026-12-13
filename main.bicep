targetScope = 'resourceGroup'

@allowed(['dev', 'staging', 'prod'])
param envName string
param location string = resourceGroup().location
param workload string = 'webdb'
param vnetAddressPrefix string = '10.0.0.0/16'

resource vnet 'Microsoft.Network/virtualNetworks@2024-01-01' = {
  name: 'vnet-${workload}-${envName}'
  location: location
  tags: {
    environment: envName
    managedBy: 'bicep'
  }
  properties: {
    addressSpace: {
      addressPrefixes: [vnetAddressPrefix]
    }
  }
}
