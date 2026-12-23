import http.server
import json
import subprocess
import sys
import threading
import time

seen = []


class Handler(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        request = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        model = request['model']
        seen.append(model)
        if model == 'bad':
            self.send_error(503)
            return
        if model == 'slow':
            time.sleep(1.4)
        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.end_headers()
        if model == 'fast':
            assert 'English (en)' in request['messages'][0]['content']
        title = 'Check whether the backend MR !99 was merged' if model == 'fast' else '过期返回'
        task = dict(title=title, description='Waiting for approval', reply=0, kind='mr', waiting=True)
        task.update(category='分支检查', categoryNames={'en': 'Branch checks', 'ja': 'ブランチの確認', 'zh-Hant': '分支檢查'})
        content = json.dumps({'tasks': [task], 'resolved': []})
        if model == 'investigation':
            data = json.loads(request['messages'][1]['content'])
            assert len(data['existing']) == 1 and data['context'] == []
            assert data['replies'] == ['MR !99 已合入主分支。']
            proof = dict(existingIndex=0, reply=0, evidence=data['replies'][0], confidence='high')
            content = json.dumps({'tasks': [task], 'resolved': [proof]})
        try:
            self.wfile.write(json.dumps({'choices': [{'message': {'content': content}}]}).encode())
        except BrokenPipeError:
            pass  # The slow request is cancelled during the provider switch.


with http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    subprocess.run([sys.argv[1], sys.argv[2], str(server.server_port), sys.argv[3]], check=True)
    assert seen == ['slow', 'bad', 'fast', 'investigation'], seen
