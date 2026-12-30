"""Measure actual inference versions through the experiment's shared Service.
Run from a pod in the cluster; use independent HTTP connections per request.
"""
import json
import sys
from collections import Counter
from urllib.request import Request, urlopen

client = {
    'age': 36, 'job': 'management', 'marital': 'single',
    'education': 'tertiary', 'default': 'no', 'balance': 391,
    'housing': 'no', 'loan': 'no', 'contact': 'unknown', 'day': 18,
    'month': 'jun', 'campaign': 1, 'pdays': -1, 'previous': 0,
    'poutcome': 'unknown',
}
endpoint = 'http://bank-marketing-canary-demo.dev.svc.cluster.local/predict'
count = int(sys.argv[1])
responses = Counter({'v1': 0, 'v2': 0})
errors = Counter()
for _ in range(count):
    try:
        request = Request(endpoint, data=json.dumps({'instances': [client]}).encode(),
                          headers={'Content-Type': 'application/json', 'Connection': 'close'}, method='POST')
        with urlopen(request, timeout=8) as response:
            result = json.load(response)
        if result.get('version') not in ('v1', 'v2') or result.get('predictions') not in (['yes'], ['no']):
            raise ValueError('Unexpected API response')
        responses[result['version']] += 1
    except Exception as exc:
        errors[type(exc).__name__] += 1
successes = sum(responses.values())
print(json.dumps({'total_requests': count, 'successful_requests': successes,
                  'versions': dict(responses), 'errors': dict(errors),
                  'observed_v2_percent': round(100 * responses['v2'] / successes, 2) if successes else None}))
