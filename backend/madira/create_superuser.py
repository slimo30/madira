import os
import django
import sys

def create_superuser():
    try:
        # Setup Django environment
        os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'madira.settings')
        django.setup()

        from django.contrib.auth import get_user_model
        
        User = get_user_model()
        USERNAME = 'madira'
        # Pre-hashed password (PBKDF2 SHA256)
        # This hash corresponds to the secure admin password
        PASSWORD_HASH = 'pbkdf2_sha256$1000000$A6drN9HKhUpfW1GUJtkXa4$F7nFsdfxYu2sTRW27Y1cpU6Y1+rkm5+rQ5iQwx8Ym0o='

        # Runs on every install, so an existing account (and its password) must
        # be left exactly as the customer set it.
        if User.objects.filter(username=USERNAME).exists():
            print(f"User '{USERNAME}' already exists, nothing changed.")
            return

        User.objects.create(
            username=USERNAME,
            password=PASSWORD_HASH,
            is_staff=True,
            is_superuser=True,
            is_active=True,
            role='admin',
        )
        print(f"Created superuser '{USERNAME}'.")

    except Exception as e:
        print(f"ERROR: Failed to create superuser: {e}")
        sys.exit(1)

if __name__ == '__main__':
    create_superuser()
