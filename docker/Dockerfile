FROM odoo:18.0

USER root

RUN pip3 install --no-cache-dir --break-system-packages \
    "google-auth>=2.29.0" \
    "requests>=2.31.0"

USER odoo
