"""Live, isolated v1.4.1 acceptance test. Requires an explicitly provisioned
disposable QA owner/business JSON outside the source tree. Never uses real staff.
Only assertions and status codes are written to the report; no credentials.
"""
import json
from pathlib import Path
import sys
import urllib.request
import urllib.error
import uuid

fixture_path = Path(sys.argv[1])
f = json.loads(fixture_path.read_text())
assert f['username'].startswith('qa141_')
base = 'https://jpyudgybisrpojbatxuz.supabase.co'
key = 'sb_publishable_Wozr6D0vfnBk2rqC0SE6zg_l-Xt1PRe'
checks = []

def request(path, body, token=None):
    headers = {'apikey': key, 'Content-Type': 'application/json'}
    if token:
        headers['Authorization'] = 'Bearer ' + token
    req = urllib.request.Request(base + path, json.dumps(body).encode(), headers)
    try:
        with urllib.request.urlopen(req, timeout=45) as r:
            return r.status, json.load(r)
    except urllib.error.HTTPError as e:
        return e.code, json.load(e)

def call(action, body=None, token=None):
    return request('/functions/v1/integrity-account', {'action': action, **(body or {})}, token)

def check(name, value):
    if not value:
        raise AssertionError(name)
    checks.append(name)
    print('PASS: ' + name, flush=True)

def login(username, password):
    status, data = call('login', {'username': username, 'password': password})
    if status != 200:
        raise AssertionError('test login status ' + str(status) + ': ' + str(data.get('error', '')))
    return data

owner = login(f['username'], f['password'])
check('isolated owner authenticates', owner['context']['profile']['id'] == f['uid'])
token = owner['access_token']
name = 'qa141_' + uuid.uuid4().hex[:12]
details = {'business_id': f['bid'], 'username': name, 'full_name': 'Disposable auth QA',
           'email': '', 'phone': '', 'role': 'sales_agent', 'is_active': True}
status, _ = call('create_user', {**details, 'password': '1234567'}, token)
check('seven-character temporary password rejected', status == 400)
status, created = call('create_user', {**details, 'password': 'abcdefgh'}, token)
check('blank email and eight lowercase characters accepted', status == 200)
target = created['user_id']
f.setdefault('created_users', []).append(target)
fixture_path.write_text(json.dumps(f))
check('create response does not return password', 'temporary_password' not in created and 'password' not in created)
first = login(name, 'abcdefgh')
check('temporary login requires personal password', first['context']['profile']['must_change_password'] is True)
status, _ = call('list_users', {'business_id': f['bid']}, first['access_token'])
check('temporary session cannot use protected features', status == 403)
status, _ = call('change_password', {'password': '1234567'}, first['access_token'])
check('seven-character personal password rejected', status == 400)
status, changed = call('change_password', {'password': '12345678'}, first['access_token'])
check('eight digits save and return a ready session', status == 200 and changed['context']['profile']['must_change_password'] is False)
status, _ = call('session', token=first['access_token'])
check('old session invalidated by password change', status == 401)
status, refreshed = request('/auth/v1/token?grant_type=refresh_token', {'refresh_token': changed['refresh_token']})
check('returned refresh token installs a new SDK session', status == 200 and refreshed['user']['id'] == target)
status, context = call('session', token=refreshed['access_token'])
check('replacement session stays ready without a password loop', status == 200 and context['profile']['must_change_password'] is False)
status, _ = call('login', {'username': name, 'password': 'abcdefgh'})
check('original temporary password no longer authenticates', status == 401)
next_login = login(name, '12345678')
check('later login uses personal password directly', next_login['context']['profile']['must_change_password'] is False)
status, users = call('list_users', {'business_id': f['bid']}, token)
check('internal auth address is hidden from user management', status == 200 and next(u for u in users['users'] if u['user_id'] == target)['email'] == '')
status, _ = call('reset_password', {'business_id': f['bid'], 'user_id': target, 'password': '7654321'}, token)
check('short owner reset rejected before revoking access', status == 400)
status, _ = call('session', token=next_login['access_token'])
check('invalid reset leaves valid session intact', status == 200)
status, reset = call('reset_password', {'business_id': f['bid'], 'user_id': target, 'password': '87654321'}, token)
check('owner-chosen eight-digit reset accepted without echo', status == 200 and 'temporary_password' not in reset)
status, _ = call('session', token=next_login['access_token'])
check('owner reset blocks previous sessions', status == 401)
status, _ = call('login', {'username': name, 'password': '12345678'})
check('previous personal password fails after reset', status == 401)
reset_login = login(name, '87654321')
check('owner reset requires a personal password again', reset_login['context']['profile']['must_change_password'] is True)
status, changed_again = call('change_password', {'password': ' abcdef '}, reset_login['access_token'])
check('spaces are preserved and second password change opens account', status == 200 and changed_again['context']['profile']['must_change_password'] is False)
last = login(name, ' abcdef ')
check('subsequent login with exact personal password succeeds', last['context']['profile']['must_change_password'] is False)
Path('validation/auth-sync/live-password-flow-v1.4.1.json').write_text(json.dumps({
    'passed': len(checks), 'checks': checks, 'isolated_business': f['bid'],
    'real_staff_modified': False, 'fixtures_cleaned': False,
}, indent=2) + '\n')

