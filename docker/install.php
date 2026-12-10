<?php

/**
 * Env-driven, non-interactive TastyIgniter install for the Docker image.
 *
 * Mirrors the steps of core's `igniter:install` command and ti-ext-user's
 * admin "Complete Setup" form (Login::onCompleteSetup), so a container can
 * install with no prompts and no browser step. Keep it in step with both;
 * the CI smoke test exists to catch drift.
 *
 *   php install.php           install if not installed yet (idempotent)
 *   php install.php --check   exit 0 if installed, 1 if not
 *   php install.php --status  print install state as JSON
 */

use Igniter\Flame\Support\Facades\Igniter;
use Igniter\Local\Models\Location;
use Igniter\Main\Models\Theme;
use Igniter\System\Database\Seeds\DatabaseSeeder;
use Igniter\System\Models\Country;
use Igniter\System\Models\Language;
use Igniter\System\Models\Settings;
use Igniter\User\Facades\AdminAuth;
use Igniter\User\Models\User;
use Igniter\User\Models\UserGroup;
use Igniter\User\Models\UserRole;
use Illuminate\Contracts\Console\Kernel;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Validator;
use Illuminate\Validation\Rules\Password;

const APP_DIR = '/app';

function out(string $message): void
{
    fwrite(STDERR, "[tastyigniter] {$message}\n");
}

function envv(string $key, ?string $default = null): ?string
{
    $value = getenv($key);

    return ($value === false || $value === '') ? $default : $value;
}

function envBool(string $key, bool $default = false): bool
{
    $value = envv($key);

    return $value === null ? $default : filter_var($value, FILTER_VALIDATE_BOOL);
}

function isInstalled(): bool
{
    return Igniter::hasDatabase(true) && Settings::getPref('ti_setup') === 'installed';
}

function artisan(string $command, array $parameters = []): void
{
    $exitCode = Artisan::call($command, $parameters + ['--no-interaction' => true]);
    $output = trim(Artisan::output());
    if ($output !== '') {
        out($output);
    }
    if ($exitCode !== 0) {
        throw new RuntimeException("`{$command}` failed with exit code {$exitCode}");
    }
}

function adminValues(): ?array
{
    $values = [
        'name' => envv('TI_ADMIN_NAME'),
        'email' => envv('TI_ADMIN_EMAIL'),
        'password' => envv('TI_ADMIN_PASSWORD'),
    ];

    $set = array_filter($values, fn($v) => $v !== null);
    if ($set === []) {
        return null;
    }
    if (count($set) !== count($values)) {
        throw new RuntimeException('Set all of TI_ADMIN_NAME, TI_ADMIN_EMAIL and TI_ADMIN_PASSWORD, or none.');
    }

    // Same rules as the admin Complete Setup form.
    $validator = Validator::make($values, [
        'name' => ['required', 'string', 'between:2,255'],
        'email' => ['required', 'email'],
        'password' => ['required', Password::min(8)->numbers()->symbols()->letters()->mixedCase()],
    ]);
    if ($validator->fails()) {
        throw new RuntimeException('Invalid admin settings: '.implode(' ', $validator->errors()->all()));
    }

    return $values;
}

function createAdmin(array $admin): void
{
    if (User::query()->exists()) {
        out('An admin user already exists; skipping admin creation.');

        return;
    }

    AdminAuth::getProvider()->register([
        'email' => $admin['email'],
        'name' => $admin['name'],
        'language_id' => Language::first()->language_id,
        'user_role_id' => UserRole::first()->user_role_id,
        'username' => envv('TI_ADMIN_USERNAME', 'admin'),
        'password' => $admin['password'],
        'super_user' => true,
        'groups' => [UserGroup::first()->user_group_id],
        'locations' => [Location::first()->location_id],
    ], true);

    out("Created super admin {$admin['email']}.");
}

function updateFirstLocation(string $siteName, string $siteEmail): void
{
    $location = Location::first();
    if (!$location) {
        return;
    }

    $attributes = array_filter([
        'location_name' => $siteName,
        'location_email' => $siteEmail,
        'location_telephone' => envv('TI_LOCATION_TELEPHONE'),
        'location_address_1' => envv('TI_LOCATION_ADDRESS'),
        'location_city' => envv('TI_LOCATION_CITY'),
        'location_state' => envv('TI_LOCATION_STATE'),
        'location_postcode' => envv('TI_LOCATION_POSTCODE'),
    ], fn($v) => $v !== null);

    if ($countryCode = envv('TI_LOCATION_COUNTRY')) {
        $country = Country::query()->where('iso_code_2', strtoupper($countryCode))->first();
        if (!$country) {
            throw new RuntimeException("Unknown TI_LOCATION_COUNTRY '{$countryCode}'; use an ISO 3166-1 alpha-2 code.");
        }
        $attributes['location_country_id'] = $country->getKey();
        Country::updateDefault($country->getKey());
    }

    $location->updateQuietly($attributes);
}

function install(): void
{
    $siteName = envv('TI_SITE_NAME', DatabaseSeeder::$siteName);
    $siteEmail = envv('TI_SITE_EMAIL', DatabaseSeeder::$siteEmail);

    // Validate before touching the database so a bad value fails fast.
    $admin = adminValues();

    DatabaseSeeder::$siteName = $siteName;
    DatabaseSeeder::$siteEmail = $siteEmail;
    DatabaseSeeder::$siteUrl = config('app.url');
    DatabaseSeeder::$seedDemo = envBool('TI_DEMO_DATA', false);

    out('Migrating and seeding the database...');
    artisan('igniter:up', ['--force' => true]);

    Settings::set([
        'site_name' => $siteName,
        'site_email' => $siteEmail,
        'sender_name' => $siteName,
        'sender_email' => $siteEmail,
    ]);

    foreach (['app/public/media', 'app/public/media/uploads', 'app/public/media/attachments'] as $dir) {
        File::ensureDirectoryExists(storage_path($dir), 0755);
    }

    if (!file_exists(public_path('storage'))) {
        artisan('storage:link');
    }

    artisan('igniter:theme-vendor-publish');
    Theme::syncAll();
    Theme::activateTheme(config('igniter-system.defaultTheme'), true);

    if ($admin) {
        createAdmin($admin);
        updateFirstLocation($siteName, $siteEmail);
    } else {
        out('No TI_ADMIN_* values set; finish setup in the browser at '.rtrim(config('app.url'), '/').'/admin');
    }

    // Last, so a failed install is retried on the next start.
    Settings::setPref('ti_setup', 'installed');
}

require APP_DIR.'/vendor/autoload.php';
$app = require APP_DIR.'/bootstrap/app.php';
$app->make(Kernel::class)->bootstrap();

$mode = $argv[1] ?? null;

if ($mode === '--check') {
    exit(isInstalled() ? 0 : 1);
}

if ($mode === '--status') {
    $installed = isInstalled();
    echo json_encode([
        'installed' => $installed,
        'admin_exists' => $installed && User::query()->where('super_user', true)->exists(),
    ]), PHP_EOL;
    exit(0);
}

if (isInstalled()) {
    out('Already installed.');
    exit(0);
}

try {
    install();
    out('Installation complete.');
} catch (Throwable $e) {
    out('Installation failed: '.$e->getMessage());
    exit(1);
}
