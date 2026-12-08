# php-85-fpm/Dockerfile
FROM php:8.5-fpm-alpine

# -- BAGIAN 1: Instal Dependensi OS (APK) --
RUN apk update && apk add --no-cache \
    # Dependensi Database dan Tools
    libpq-dev \
    git \
    # Dependensi Ekstensi PHP
    icu-dev \
    libzip-dev \
    libpng-dev \
    libjpeg-turbo-dev \
    gmp-dev \
    freetype-dev \
    jpeg-dev \
    libsodium-dev \
    libxml2-dev \
    gettext-dev \
    \
    && rm -rf /var/cache/apk/*

# -- BAGIAN 2: Konfigurasi dan Instal Ekstensi PHP --
# OPcache sudah menyatu di PHP 8.5, jadi tidak perlu dipasang terpisah.
RUN docker-php-ext-configure gd --with-freetype --with-jpeg \
    && docker-php-ext-install -j$(nproc) \
        intl pdo pdo_mysql pdo_pgsql pgsql zip gd sodium \
        bcmath exif pcntl soap gmp mysqli gettext \
    \
    && rm -rf /var/cache/apk/*

# Copy custom PHP ini settings
COPY custom.ini /usr/local/etc/php/conf.d/custom.ini

# Unduh dan Instal Composer
COPY --from=composer:latest /usr/bin/composer /usr/bin/composer
