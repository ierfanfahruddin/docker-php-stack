# php-74-fpm/Dockerfile
FROM php:7.4-fpm-alpine

# -- Instalasi Dependensi dan Ekstensi PHP dalam satu layer --
RUN apk add --no-cache --virtual .build-deps $PHPIZE_DEPS \
    # Dependensi OS untuk ekstensi
    && apk add --no-cache \
        postgresql-dev \
        libzip-dev \
        libpng-dev \
        libjpeg-turbo-dev \
        freetype-dev \
        icu-dev \
        libxml2-dev \
        gmp-dev \
        # Dibutuhkan oleh SLiMS (ekstensi gettext)
        gettext-dev \
    # Konfigurasi dan instal ekstensi PHP
    && docker-php-ext-configure gd --with-freetype --with-jpeg \
    && docker-php-ext-install -j$(nproc) \
        pdo_mysql pdo_pgsql pgsql \
        gd zip intl soap bcmath exif gmp mysqli gettext \
    && docker-php-ext-enable opcache \
    # Hapus build dependencies
    && apk del .build-deps

# Copy custom PHP ini settings
COPY custom.ini /usr/local/etc/php/conf.d/custom.ini

WORKDIR /var/www/html

# CATATAN: JANGAN tambahkan "chown -R www-data:www-data /var/www/html" di sini.
# /var/www/html adalah volume yang dipakai bersama SEMUA project, sehingga chown
# rekursif akan merebut ownership seluruh isi www/ dari user WSL setiap container
# restart (bikin git pull & edit dari Windows gagal "Permission denied").
# Sebagai gantinya container dijalankan sebagai UID user host lewat opsi `user:`
# di docker-compose-apache.yml.