"""Restore official Linux x64 SDKs and locked pub packages outside the source tree.

Python dependencies: PyYAML. Download checksums are verified before extraction.
"""
import concurrent.futures
import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tarfile
import time
import urllib.request
import xml.etree.ElementTree as ET
import zipfile
import yaml

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT.parents[1] / 'tools'
DOWNLOADS = TOOLS / 'downloads'


def fetch(url):
    with urllib.request.urlopen(url, timeout=90) as response:
        return response.read()


def digest(path, algorithm):
    result = hashlib.new(algorithm)
    with path.open('rb') as stream:
        while chunk := stream.read(1024 * 1024):
            result.update(chunk)
    return result.hexdigest()


def download(url, name, algorithm, expected):
    path = DOWNLOADS / name
    if path.exists() and digest(path, algorithm) == expected:
        return path
    for attempt in range(3):
        try:
            print('Downloading ' + name, flush=True)
            address = url if attempt == 0 else url + '?retry=' + str(time.time_ns())
            temporary = path.with_suffix(path.suffix + '.part')
            with urllib.request.urlopen(address, timeout=120) as response, temporary.open('wb') as output:
                shutil.copyfileobj(response, output, 1024 * 1024)
            if digest(temporary, algorithm) != expected:
                raise RuntimeError('Checksum mismatch: ' + name)
            temporary.replace(path)
            print('Verified ' + name, flush=True)
            return path
        except Exception as exc:
            if attempt == 2:
                raise
            print('Retrying ' + name + ': ' + type(exc).__name__, flush=True)


def install(job):
    url, name, algorithm, checksum, destination = job
    if destination.exists():
        return
    archive = download(url, name, algorithm, checksum)
    stage = destination.with_name(destination.name + '-extracting')
    shutil.rmtree(stage, ignore_errors=True)
    stage.mkdir(parents=True)
    if name.endswith('.zip'):
        with zipfile.ZipFile(archive) as z:
            z.extractall(stage)
            for item in z.infolist():
                path = stage / item.filename
                mode = item.external_attr >> 16
                if stat.S_ISLNK(mode):
                    target = z.read(item).decode()
                    if not (path.parent / target).resolve().is_relative_to(stage.resolve()):
                        raise RuntimeError('Archive symlink escapes SDK')
                    path.unlink()
                    path.symlink_to(target)
                elif mode and path.is_file():
                    path.chmod(mode & 0o777)
    else:
        with tarfile.open(archive) as t:
            t.extractall(stage, filter='data')
    entries = list(stage.iterdir())
    if len(entries) == 1 and entries[0].is_dir():
        entries[0].rename(destination)
        stage.rmdir()
    else:
        stage.rename(destination)
    print('Installed ' + destination.name, flush=True)


def pub_cache(lockfiles):
    packages = {}
    for filename in lockfiles:
        for name, package in yaml.safe_load(filename.read_text())['packages'].items():
            if package['source'] == 'hosted':
                assert package['description']['url'] == 'https://pub.dev'
                packages[(name, package['version'])] = package['description']['sha256']
    cache = Path(os.environ.get('PUB_CACHE', str(Path.home() / '.pub-cache')))
    def package(item):
        (name, version), checksum = item
        destination = cache / 'hosted/pub.dev' / (name + '-' + version)
        hashfile = cache / 'hosted-hashes/pub.dev' / (name + '-' + version + '.sha256')
        if destination.exists() and hashfile.exists() and hashfile.read_text().strip() == checksum:
            return
        archive = download(f'https://pub.dev/api/archives/{name}-{version}.tar.gz',
                           f'{name}-{version}.tar.gz', 'sha256', checksum)
        destination.mkdir(parents=True, exist_ok=True)
        with tarfile.open(archive) as t:
            t.extractall(destination, filter='data')
        hashfile.parent.mkdir(parents=True, exist_ok=True)
        hashfile.write_text(checksum)
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        list(pool.map(package, packages.items()))
    print('Verified pub packages: ' + str(len(packages)), flush=True)


def main():
    DOWNLOADS.mkdir(parents=True, exist_ok=True)
    urls = [
        'https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json',
        'https://dl.google.com/android/repository/repository2-1.xml',
        'https://corretto.aws/downloads/latest_checksum/amazon-corretto-17-x64-linux-jdk.tar.gz',
        'https://downloads.gradle.org/distributions/gradle-9.3.1-bin.zip.sha256',
    ]
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        flutter_raw, android_raw, jdk_checksum, gradle_checksum = list(pool.map(fetch, urls))
    releases = json.loads(flutter_raw)
    flutter = next(r for r in releases['releases'] if r['version'] == '3.47.7' and r['channel'] == 'stable')
    jobs = [(releases['base_url'] + '/' + flutter['archive'], 'flutter.tar.xz', 'sha256', flutter['sha256'], TOOLS / 'flutter'),
            ('https://corretto.aws/downloads/latest/amazon-corretto-17-x64-linux-jdk.tar.gz', 'jdk17.tar.gz', 'md5', jdk_checksum.decode().strip(), TOOLS / 'jdk-17')]
    desired = {'platform-36_r02.zip': 'platforms/android-36',
               'build-tools_r36_linux.zip': 'build-tools/36.0.0',
               'android-ndk-r28c-linux.zip': 'ndk/28.2.13676358',
               'cmake-3.22.1-linux.zip': 'cmake/3.22.1',
               'platform-tools_r37.0.3-linux.zip': 'platform-tools',
               'commandlinetools-linux-16111833_latest.zip': 'cmdline-tools/latest'}
    for p in ET.fromstring(android_raw).findall('remotePackage'):
        for a in p.findall('./archives/archive'):
            name = a.findtext('complete/url')
            if name in desired and a.findtext('host-os') in (None, 'linux'):
                jobs.append(('https://dl.google.com/android/repository/' + name, name, 'sha1',
                             a.findtext('complete/checksum'), TOOLS / 'android-sdk' / desired.pop(name)))
    if desired:
        raise RuntimeError('Pinned SDK archives missing from official metadata: ' + str(desired))
    jobs.append(('https://downloads.gradle.org/distributions/gradle-9.3.1-bin.zip', 'gradle-9.3.1-bin.zip',
                 'sha256', gradle_checksum.decode().strip(), TOOLS / 'gradle-9.3.1'))
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        list(pool.map(install, jobs))
    number = int(hashlib.md5(b'https://services.gradle.org/distributions/gradle-9.3.1-bin.zip').hexdigest(), 16)
    wrapper_hash = ''
    while number:
        wrapper_hash = '0123456789abcdefghijklmnopqrstuvwxyz'[number % 36] + wrapper_hash
        number //= 36
    wrapper = Path.home() / '.gradle/wrapper/dists/gradle-9.3.1-bin' / wrapper_hash
    wrapper.mkdir(parents=True, exist_ok=True)
    if not (wrapper / 'gradle-9.3.1').exists():
        (wrapper / 'gradle-9.3.1').symlink_to(TOOLS / 'gradle-9.3.1', target_is_directory=True)
    (wrapper / 'gradle-9.3.1-bin.zip.ok').touch()
    manifest = [{'url': j[0], 'archive': j[1], 'algorithm': j[2], 'expected': j[3],
                 'sha256': digest(DOWNLOADS / j[1], 'sha256')} for j in jobs]
    (ROOT / 'validation/auth-sync/toolchain-checksums.json').write_text(json.dumps(manifest, indent=2) + '\n')
    pub_cache([ROOT / 'pubspec.lock', TOOLS / 'flutter/packages/flutter_tools/pubspec.lock'])
    subprocess.run([str(TOOLS / 'flutter/bin/cache/dart-sdk/bin/dart'), 'pub', 'get', '--offline'],
                   cwd=TOOLS / 'flutter/packages/flutter_tools', check=True)
    print('Build toolchain ready: ' + str(TOOLS), flush=True)


if __name__ == '__main__':
    main()
