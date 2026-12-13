using 'main.bicep'

param envName = 'prod'
param adminPassword = readEnvironmentVariable('ADMIN_PASSWORD', '')
param vnetAddressPrefix = '10.2.0.0/16'
param subnetWebAddressPrefix = '10.2.0.0/24'
param subnetDbAddressPrefix = '10.2.1.0/24'
