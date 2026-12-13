using 'main.bicep'

param envName = 'dev'
param adminPassword = readEnvironmentVariable('ADMIN_PASSWORD', '')
