"""Publish Relay's assets on Workers and its public site and click collector on Pages."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import tempfile


def build(directory):
    root = Path(__file__).resolve().parent.parent
    output = directory / '.cloudflare/output/v1'
    worker = output / 'workers/default'
    assets = worker / 'assets'
    bundle = worker / 'bundle'
    assets.mkdir(parents=True)
    bundle.mkdir()
    files = subprocess.check_output(['git', 'ls-files', '-z', 'landing/'], cwd=root)
    for filename in files.decode().split('\0'):
        source = root / filename
        if source.suffix not in {'.html', '.css', '.js', '.png', '.jpg', '.webp', '.xml', '.txt'} or source.is_symlink():
            continue
        target = assets / source.relative_to(root / 'landing')
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
    page = assets / 'index.html'
    html = page.read_text()
    css = (assets / 'style.css').read_text()
    html = html.replace('<link rel="stylesheet" href="style.css">', f'<style>{css}</style>')
    page.write_text(html)
    shutil.copyfile(root / 'website/origin.mjs', bundle / 'origin.mjs')
    (output / 'config.json').write_text(json.dumps({'buildContext': {'isPreview': False}}))
    config = {
        'name': 'relay',
        'compatibilityDate': '2026-12-22',
        'workersDev': True,
        'previewUrls': False,
        'assets': {'runWorkerFirst': True},
        'env': {'ASSETS': {'type': 'assets'}},
        'observability': {
            'enabled': True,
            'redactQueryString': True,
            'logs': {'enabled': True, 'invocationLogs': False},
            'traces': {'enabled': True, 'headSamplingRate': 0.01},
        },
        'manifest': {
            'type': 'complete',
            'mainModule': 'origin.mjs',
            'modules': {'origin.mjs': {'type': 'esm'}},
        },
    }
    (worker / 'worker.config.json').write_text(json.dumps(config))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--dry-run', action='store_true')
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as temp:
        build(Path(temp))
        flags = ['--dry-run'] if args.dry_run else []
        subprocess.run(['cf', 'deploy', '--prebuilt', *flags], cwd=temp, check=True)
        pages = ['cf', 'pages', 'deployments', 'create', 'relaytodo', '--branch', 'main',
                 '--manifest', '{}', '--worker-js', str(Path(__file__).with_name('worker.mjs').resolve())]
        result = subprocess.check_output([*pages, *flags], cwd=temp, text=True)
        deployment = json.loads(result)
        print(result if args.dry_run else f"Pages deployment submitted: {deployment['url']}")
