FROM nginx:alpine

# Remove default nginx config
RUN rm /etc/nginx/conf.d/default.conf

# Copy our nginx config
COPY nginx.conf /etc/nginx/conf.d/pos.conf

# Copy the Flutter web build (will be placed here during deployment)
COPY web/ /usr/share/nginx/html/pos/

# The Jarz Studio web build (deploy_web.ps1 -App studio); /studio/ is served beside /pos/.
COPY studio-web/ /usr/share/nginx/html/studio/

# The Jarz Staff web build (deploy_web.ps1 -App staff); /staff/ is served beside /pos/ and /studio/.
# Each app has its own directory on the server, so deploying one never rewrites another's.
COPY staff-web/ /usr/share/nginx/html/staff/

# Internal APK download pages. The durable store /home/ubuntu/pos-web/downloads holds POS at its top
# level (mirrored into web/download -> /pos/download/ by deploy_web.ps1 and publish_apk.ps1) and
# Studio / Staff in downloads/studio and downloads/staff (scripts/publish_apk.ps1 -App studio|staff).
# Copying the store straight from the build context means ANY web deploy rebuild keeps every app's
# APK page, whatever was wiped from web/, studio-web/ or staff-web/. The store must exist on the
# server (publish_apk.ps1 and deploy_web.ps1 create it). The POS mirror also drags the two
# subdirectories into /pos/download/, so they are removed there.
COPY downloads/ /tmp/downloads/
RUN set -e; \
    for app in studio staff; do \
      mkdir -p /usr/share/nginx/html/$app/download; \
      if [ -d /tmp/downloads/$app ]; then cp -a /tmp/downloads/$app/. /usr/share/nginx/html/$app/download/; fi; \
      rm -rf /usr/share/nginx/html/pos/download/$app; \
    done; \
    rm -rf /tmp/downloads

EXPOSE 80
