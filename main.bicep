targetScope = 'resourceGroup'

@allowed(['dev', 'staging', 'prod'])
param envName string
param location string = resourceGroup().location
param workload string = 'webdb'
param vmSize string = 'Standard_F1als_v7'

param adminUsername string = 'linuxadmin'
@secure()
param adminPassword string

var tags = {
  environment: envName
  managedBy: 'bicep'
}

var vnetAddressPrefix = '10.0.0.0/16'
var subnetWebAddressPrefix = '10.0.0.0/24'
var subnetDbAddressPrefix = '10.0.1.0/24'

// Resource: Shared Network Security Group
resource nsg 'Microsoft.Network/networkSecurityGroups@2024-10-01' = {
  name: 'nsg-shared-${workload}-${envName}-01'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'in-allow-ssh-admin'
        properties: {
          description: 'Allow SSH'
          protocol: 'Tcp'
          sourcePortRange: '*'
          destinationPortRange: '22'
          sourceAddressPrefix: '*'
          destinationAddressPrefix: subnetWebAddressPrefix
          access: 'Allow'
          priority: 400
          direction: 'Inbound'
        }
      }
      {
        name: 'in-allow-http-from-internet-to-web'
        properties: {
          description: 'Allow HTTP from the Internet to the web subnet.'
          protocol: 'Tcp'
          sourcePortRange: '*'
          destinationPortRange: '80'
          sourceAddressPrefix: 'Internet'
          destinationAddressPrefix: subnetWebAddressPrefix
          access: 'Allow'
          priority: 410
          direction: 'Inbound'
        }
      }
      {
        name: 'in-allow-db-from-web'
        properties: {
          description: 'Allow DB traffic from the web subnet only.'
          protocol: 'Tcp'
          sourcePortRange: '*'
          destinationPortRange: '5432'
          sourceAddressPrefix: subnetWebAddressPrefix
          destinationAddressPrefix: subnetDbAddressPrefix
          access: 'Allow'
          priority: 420
          direction: 'Inbound'
        }
      }
      {
        name: 'in-deny-all-to-db'
        properties: {
          description: 'Deny everything else to the db subnet.'
          protocol: '*'
          sourcePortRange: '*'
          destinationPortRange: '*'
          sourceAddressPrefix: '*'
          destinationAddressPrefix: subnetDbAddressPrefix
          access: 'Deny'
          priority: 430
          direction: 'Inbound'
        }
      }
    ]
  }
}

// Resource: Virtual Network and Subnets (NSG attached inline)
resource vnet 'Microsoft.Network/virtualNetworks@2024-10-01' = {
  name: 'vnet-${workload}-${envName}'
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [vnetAddressPrefix]
    }
    subnets: [
      {
        name: 'snet-${workload}-${envName}-web-01'
        properties: {
          addressPrefix: subnetWebAddressPrefix
          networkSecurityGroup: { id: nsg.id }
        }
      }
      {
        name: 'snet-${workload}-${envName}-db-01'
        properties: {
          addressPrefix: subnetDbAddressPrefix
          networkSecurityGroup: { id: nsg.id }
        }
      }
    ]
  }
}

// Resource: Public IP Address
resource pip 'Microsoft.Network/publicIPAddresses@2024-10-01' = {
  name: 'pip-web-${workload}-${envName}-01'
  location: location
  tags: tags
  sku: { name: 'Standard' }
  properties: { publicIPAllocationMethod: 'Static' }
}

// Resource: Network Interface (web)
resource webNic 'Microsoft.Network/networkInterfaces@2024-10-01' = {
  name: 'nic-web-${workload}-${envName}-01'
  location: location
  tags: tags
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig-web-01'
        properties: {
          privateIPAllocationMethod: 'Dynamic'
          subnet: { id: vnet.properties.subnets[0].id }
          publicIPAddress: { id: pip.id }
        }
      }
    ]
  }
}

// Resource: Network Interface (db)
resource dbNic 'Microsoft.Network/networkInterfaces@2024-10-01' = {
  name: 'nic-db-${workload}-${envName}-01'
  location: location
  tags: tags
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig-db-01'
        properties: {
          privateIPAllocationMethod: 'Dynamic'
          subnet: { id: vnet.properties.subnets[1].id }
        }
      }
    ]
  }
}

// Resource: Availability Set
resource avset 'Microsoft.Compute/availabilitySets@2025-04-01' = {
  name: 'avset-${workload}-${envName}-01'
  location: location
  tags: tags
  sku: { name: 'Aligned' }
  properties: {
    platformFaultDomainCount: 2
    platformUpdateDomainCount: 5
  }
}

// Resource: Web VM
resource webVm 'Microsoft.Compute/virtualMachines@2024-11-01' = {
  name: 'vm-${workload}-${envName}-web-01'
  location: location
  tags: tags
  properties: {
    hardwareProfile: { vmSize: vmSize }
    availabilitySet: { id: avset.id }
    osProfile: {
      computerName: 'vm-${workload}-${envName}-web-01'
      adminUsername: adminUsername
      adminPassword: adminPassword
      linuxConfiguration: {
        disablePasswordAuthentication: false
      }
    }
    storageProfile: {
      imageReference: {
        publisher: 'Canonical'
        offer: 'ubuntu-24_04-lts'
        sku: 'server'
        version: 'latest'
      }
      osDisk: {
        name: 'osdisk-vm-${workload}-${envName}-web-01'
        caching: 'ReadWrite'
        createOption: 'FromImage'
        managedDisk: { storageAccountType: 'Standard_LRS' }
      }
    }
    networkProfile: {
      networkInterfaces: [{ id: webNic.id }]
    }
    diagnosticsProfile: {
      bootDiagnostics: { enabled: true }
    }
  }
}


// Resource: DB VM
resource dbVm 'Microsoft.Compute/virtualMachines@2024-11-01' = {
  name: 'vm-${workload}-${envName}-db-01'
  location: location
  tags: tags
  properties: {
    hardwareProfile: { vmSize: vmSize }
    availabilitySet: { id: avset.id }
    osProfile: {
      computerName: 'vm-${workload}-${envName}-db-01'
      adminUsername: adminUsername
      adminPassword: adminPassword
      linuxConfiguration: {
        disablePasswordAuthentication: false
      }
    }
    storageProfile: {
      imageReference: {
        publisher: 'Canonical'
        offer: 'ubuntu-24_04-lts'
        sku: 'server'
        version: 'latest'
      }
      osDisk: {
        name: 'osdisk-vm-${workload}-${envName}-db-01'
        caching: 'ReadWrite'
        createOption: 'FromImage'
        managedDisk: { storageAccountType: 'Standard_LRS' }
      }
    }
    networkProfile: {
      networkInterfaces: [{ id: dbNic.id }]
    }
    diagnosticsProfile: {
      bootDiagnostics: { enabled: true }
    }
  }
}

