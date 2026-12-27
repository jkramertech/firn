#!/usr/bin/env python3
"""Prints the SideStore/AltStore source for a release: make_source.py OWNER/REPO TAG IPA"""
import json, os, plistlib, sys, zipfile
from datetime import datetime, timezone
repo, tag, ipa = sys.argv[1:]
info = plistlib.loads(zipfile.ZipFile(ipa).read('Payload/Firn.app/Info.plist'))
assert not tag.startswith('v') or info['CFBundleShortVersionString'] == tag[1:], f"{tag} but the app says {info['CFBundleShortVersionString']}"
raw = f'https://raw.githubusercontent.com/{repo}/main'
text = 'A ski tracker without account, feed or subscription.'
print(json.dumps({
    'name': 'Firn', 'identifier': 'io.github.jkramer5103.firn.source', 'subtitle': text, 'tintColor': '#E8472B',
    'iconURL': f'{raw}/ios/App/Assets.xcassets/AppIcon.appiconset/icon.png',
    'apps': [{
        'name': 'Firn', 'bundleIdentifier': info['CFBundleIdentifier'], 'developerName': repo.split('/')[0], 'subtitle': text,
        'localizedDescription': 'Records your ski days: runs, lifts, climbs and breaks, with the names of the pistes in the Alps, offline. Imports Ski Tracks backups.',
        'iconURL': f'{raw}/ios/App/Assets.xcassets/AppIcon.appiconset/icon.png', 'tintColor': '#E8472B', 'category': 'sports',
        'versions': [{'version': info['CFBundleShortVersionString'], 'buildVersion': info['CFBundleVersion'], 'date': datetime.now(timezone.utc).isoformat(timespec='seconds'),
                      'size': os.path.getsize(ipa), 'minOSVersion': info['MinimumOSVersion'], 'downloadURL': f'https://github.com/{repo}/releases/download/{tag}/Firn.ipa'}],
        'appPermissions': {'entitlements': [], 'privacy': {k: info[k] for k in ('NSLocationWhenInUseUsageDescription', 'NSLocationAlwaysAndWhenInUseUsageDescription', 'NSMotionUsageDescription')}},
    }],
}, indent=2))
