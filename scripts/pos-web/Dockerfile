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

EXPOSE 80
