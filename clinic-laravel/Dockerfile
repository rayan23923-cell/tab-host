# syntax=docker/dockerfile:1
# Two images from one file: `app` (PHP-FPM with the application) and `web` (nginx with the public files).

FROM composer:2 AS vendor
WORKDIR /app
COPY composer.json composer.lock ./
RUN composer install --no-dev --no-interaction --no-progress --no-scripts --prefer-dist --optimize-autoloader
COPY . .
RUN composer dump-autoload --no-dev --optimize --no-interaction --no-scripts

FROM php:8.3-fpm-alpine AS app
RUN apk add --no-cache icu-libs libzip mariadb-client \
    && apk add --no-cache --virtual .build $PHPIZE_DEPS icu-dev libzip-dev \
    && docker-php-ext-install -j"$(nproc)" pdo_mysql intl zip opcache pcntl \
    && apk del .build
COPY docker/php/php.ini /usr/local/etc/php/conf.d/zz-clinic.ini
WORKDIR /var/www/html
COPY --from=vendor /app /var/www/html
COPY docker/entrypoint.sh /usr/local/bin/clinic-entrypoint
RUN chmod +x /usr/local/bin/clinic-entrypoint \
    && rm -rf tests docker database/*.sqlite bootstrap/cache/*.php \
    && mkdir -p storage/framework/cache storage/framework/sessions storage/framework/views storage/logs storage/app/private bootstrap/cache \
    && chown -R www-data:www-data storage bootstrap/cache
ENTRYPOINT ["clinic-entrypoint"]
CMD ["php-fpm"]

FROM nginx:1.27-alpine AS web
COPY docker/nginx/default.conf /etc/nginx/conf.d/default.conf
COPY --from=app /var/www/html/public /var/www/html/public
