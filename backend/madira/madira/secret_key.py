"""Per-installation secret key, created on first start and kept in a local file."""

import os
import tempfile

from django.core.management.utils import get_random_secret_key


def get_secret_key(path):
    """Return the key stored in `path`, creating it if needed.

    The backend starts several workers at once, so the complete file is written
    under a temporary name and then put in place in one step. Whoever is first
    wins, and every worker reads the same key.
    """
    if not path.exists():
        fd, temp_name = tempfile.mkstemp(dir=path.parent, prefix='.secret_key_')
        try:
            with os.fdopen(fd, 'w', encoding='ascii') as temp_file:
                temp_file.write(get_random_secret_key())
            try:
                # Both calls fail instead of overwriting an existing key.
                # (rename() only behaves like that on Windows.)
                if os.name == 'nt':
                    os.rename(temp_name, path)
                else:
                    os.link(temp_name, path)
            except FileExistsError:
                pass
        finally:
            if os.path.exists(temp_name):
                os.unlink(temp_name)

    key = path.read_text(encoding='ascii').strip()
    if not key:
        raise RuntimeError(f'{path} is empty: delete it and start again')
    return key
