using 'main.bicep'

param envName = 'staging'
param adminPassword = readEnvironmentVariable('ADMIN_PASSWORD', '')
param vnetAddressPrefix = '10.1.0.0/16'
param subnetWebAddressPrefix = '10.1.0.0/24'
param subnetDbAddressPrefix = '10.1.1.0/24'
