<?php

// Block until the MySQL server in DB_* accepts connections, or give up.

$host = getenv('DB_HOST') ?: '127.0.0.1';
$port = getenv('DB_PORT') ?: '3306';
$user = getenv('DB_USERNAME') ?: 'root';
$pass = getenv('DB_PASSWORD') ?: '';
$timeout = (int)(getenv('DB_WAIT_TIMEOUT') ?: 120);

$dsn = sprintf('mysql:host=%s;port=%s', $host, $port);
$deadline = time() + $timeout;

while (true) {
    try {
        new PDO($dsn, $user, $pass, [PDO::ATTR_TIMEOUT => 3]);
        exit(0);
    } catch (PDOException $e) {
        if (time() >= $deadline) {
            fwrite(STDERR, "[tastyigniter] Database at {$host}:{$port} not reachable after {$timeout}s: {$e->getMessage()}\n");
            exit(1);
        }
        fwrite(STDERR, "[tastyigniter] Waiting for database at {$host}:{$port}...\n");
        sleep(2);
    }
}
