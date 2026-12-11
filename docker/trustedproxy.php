<?php

/*
 * Added by the TastyIgniter Docker image.
 *
 * Laravel's TrustProxies middleware reads this when the app doesn't set its
 * trusted proxies in code. That holds for the app/Http/Middleware/TrustProxies
 * skeleton and for the slim structure (bootstrap/app.php) alike.
 *
 *   TRUSTED_PROXIES=*                          trust whichever proxy connects
 *   TRUSTED_PROXIES=10.0.0.5,172.16.0.0/12     trust these IPs or CIDR ranges
 *
 * Empty or unset trusts no proxy.
 */

return [
    'proxies' => env('TRUSTED_PROXIES') ?: null,
];
