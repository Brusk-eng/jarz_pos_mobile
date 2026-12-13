# pos-web is an nginx that SERVES FILES FROM BIND MOUNTS; nothing about the apps is baked in.
# (docker-compose.yml mounts them.)
#   /home/ubuntu/pos-web/live       -> /usr/share/nginx/html           (read-only)
#       releases/<app>-<id>/ holds each deployed build; pos, studio and staff are symlinks to the
#       current release. deploy_web.ps1 swaps those symlinks, so a deploy never touches Docker.
#   /home/ubuntu/pos-web/downloads  -> /usr/share/nginx/html/_downloads (read-only)
#       the durable APK store (POS at its top level, studio/ and staff/ below it).
#   /home/ubuntu/pos-web/conf.d     -> /etc/nginx/conf.d               (read-only)
#       pos.conf = scripts/pos-web/nginx.conf; a change needs only `nginx -s reload`.
# This image therefore changes only when the nginx base image does. It is built once by the
# one-time migration (scripts/pos-web/pos-web-layout.ps1) and again only if this file changes.
FROM nginx:alpine

# The conf.d bind mount supplies pos.conf; drop the stock default so the image alone is inert.
RUN rm -f /etc/nginx/conf.d/default.conf

EXPOSE 80
