# Mounted into /etc/nginx/conf.d/dev-nocache/dev-nocache.inc by docker-compose.dev.yml
# so dev refreshes never hit Nginx proxy cache.
set $force_skip_cache 1;
