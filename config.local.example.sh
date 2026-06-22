# Copy to config.local.sh and fill in your router admin password
# cp config.local.example.sh config.local.sh && chmod 600 config.local.sh
export GLINET_HOST='192.168.8.1'
export GLINET_USER='root'
export GLINET_PASSWORD='your-admin-password-here'

# Technitium DNS — primary resolver on Mac mini
export TECHNITIUM_DNS_HOST='192.168.8.2'
export TECHNITIUM_WEB_PORT='5380'
export TECHNITIUM_USER='admin'
export TECHNITIUM_PASSWORD='your-technitium-admin-password'
