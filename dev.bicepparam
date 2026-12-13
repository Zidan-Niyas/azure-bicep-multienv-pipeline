using 'main.bicep'

param envName = 'dev'
param adminPassword = readEnvironmentVariable('ADMIN_PASSWORD', '')
param vnetAddressPrefix = '10.0.0.0/16'
param subnetWebAddressPrefix = '10.0.0.0/24'
param subnetDbAddressPrefix = '10.0.1.0/24'
