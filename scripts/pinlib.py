"""Shared helpers for the scripts that update a package's version/hash pin."""
import base64
import re
import subprocess

VERSION = re.compile(r'[0-9]+(?:\.[0-9]+)+')


def fetch(url, target=None, config=''):
    """Download with curl, retrying transient failures; return text when no target.

    `config` carries curl options that must stay out of the process list and
    out of error messages, such as an authorization header.
    """
    command = ['curl', '--fail', '--silent', '--show-error', '--location',
               '--retry', '5', '--retry-all-errors', '--retry-delay', '10',
               '--connect-timeout', '30', '--max-time', '900', '--config', '-',
               '--output', str(target) if target else '-', url]
    result = subprocess.run(command, input=config, text=True, check=True,
                            stdout=None if target else subprocess.PIPE)
    return None if target else result.stdout


def version_key(version):
    if not VERSION.fullmatch(version):
        raise ValueError(f'Unexpected version: {version!r}')
    return tuple(int(part) for part in version.split('.'))


def sri(sha256_hex):
    if not re.fullmatch(r'[0-9a-f]{64}', sha256_hex):
        raise ValueError(f'Unexpected SHA-256: {sha256_hex!r}')
    return 'sha256-' + base64.b64encode(bytes.fromhex(sha256_hex)).decode()


def rewrite_pin(module, version, source_hash, label):
    """Replace the module's single version and hash together, never downgrading."""
    original = module.read_text()
    current = re.findall(r'(?m)^\s*version = "([^"]+)";$', original)
    if len(current) != 1 or len(re.findall(r'(?m)^\s*hash = "[^"]+";$', original)) != 1:
        raise ValueError(f'Expected exactly one {label} version and source hash')
    if version_key(version) < version_key(current[0]):
        raise ValueError(f'Refusing to downgrade {label} from {current[0]} to {version}')
    updated = re.sub(r'(?m)^(\s*version = ")[^"]+(";)$',
                     lambda match: match[1] + version + match[2], original)
    updated = re.sub(r'(?m)^(\s*hash = ")[^"]+(";)$',
                     lambda match: match[1] + source_hash + match[2], updated)
    if updated == original:
        print(f'{label} {version} is already current')
        return False
    module.write_text(updated)
    print(f'Updated {label} from {current[0]} to {version} ({source_hash})')
    return True
