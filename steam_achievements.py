"""Read-only Steam achievements adapter. Credentials remain on the server."""
import json
import math
from urllib.parse import urlencode, urlsplit
from urllib.request import urlopen

ROOT = 'https://api.steampowered.com/ISteamUserStats/'

def request(method, version, **params):
    url = ROOT + method + '/v' + str(version) + '/?' + urlencode(params)
    with urlopen(url, timeout=12) as response:
        # Bound upstream payload size; never pass through arbitrary JSON or keys.
        body = response.read(8 * 1024 * 1024 + 1)
    if len(body) > 8 * 1024 * 1024:
        raise ValueError('Steam response too large')
    return json.loads(body)

def optional_read(method, version, **params):
    try:
        return request(method, version, **params)
    except (OSError, ValueError, TypeError):
        return {}

def text(value, limit=2000):
    return value[:limit] if isinstance(value, str) else ''

def image(value):
    if not isinstance(value, str):
        return ''
    try:
        parsed = urlsplit(value)
    except ValueError:
        return ''
    return value if parsed.scheme == 'https' and parsed.hostname and not parsed.username and len(value) <= 2048 else ''

def merge(player, schema, rarity):
    stats = player.get('playerstats', {})
    raw = stats.get('achievements')
    # An inaccessible profile or unsupported game is not zero unlocked.
    if stats.get('success') is not True or not isinstance(raw, list):
        raise ValueError('Steam achievements unavailable')
    if len(raw) > 20000:
        raise ValueError('Steam response too large')
    definitions = {row['name']: row for row in
                   schema.get('game', {}).get('availableGameStats', {}).get('achievements', [])
                   if isinstance(row, dict) and isinstance(row.get('name'), str)}
    rates = {}
    for row in rarity.get('achievementpercentages', {}).get('achievements', []):
        if not isinstance(row, dict):
            continue
        name, value = row.get('name'), row.get('percent')
        if isinstance(name, str) and type(value) in (float, int) and math.isfinite(value) and 0 <= value <= 100:
            rates[name] = value
    result = []
    seen = set()
    for row in raw:
        if not isinstance(row, dict):
            raise ValueError('Invalid achievement')
        ident = row.get('apiname')
        unlocked = row.get('achieved')
        if not isinstance(ident, str) or not ident or type(unlocked) is not int or unlocked not in (0, 1):
            raise ValueError('Invalid achievement')
        if ident in seen:
            continue
        seen.add(ident)
        spec = definitions.get(ident, {})
        secret = spec.get('hidden') == 1 and not unlocked
        stamp = row.get('unlocktime')
        result.append(dict(
            id=ident, name='隐藏成就' if secret else text(row.get('name') or spec.get('displayName') or ident),
            description='' if secret else text(row.get('description') or spec.get('description')),
            unlocked=bool(unlocked), unlockTime=stamp if unlocked and type(stamp) is int and 0 < stamp < 4102444800 else None,
            icon='' if secret else image(spec.get('icon' if unlocked else 'icongray')),
            rarity=None if secret else rates.get(ident)
        ))
    return sorted(result, key=lambda row: (not row['unlocked'], -(row['unlockTime'] or 0), row['id']))

def fetch(uid, appid, key):
    player = request('GetPlayerAchievements', 1, key=key, steamid=uid, appid=appid, l='schinese')
    # Check the primary response before spending two further requests.
    merge(player, {}, {})
    schema = optional_read('GetSchemaForGame', 2, key=key, appid=appid, l='schinese')
    rarity = optional_read('GetGlobalAchievementPercentagesForApp', 2, gameid=appid)
    try:
        return merge(player, schema, rarity)
    except (AttributeError, TypeError, ValueError):
        return merge(player, {}, {})
