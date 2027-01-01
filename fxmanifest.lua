fx_version 'cerulean'
game 'gta5'

name 'player_detection'
author 'openlewa'
description 'Time-based expanding minimap ping that reveals other players on contact'
version '1.0.0'

lua54 'yes'
use_experimental_fxv2_oal 'yes'

shared_script '@ox_lib/init.lua'

client_script 'client.lua'
server_script 'server.lua'

files {
    'config/settings.json'
}
