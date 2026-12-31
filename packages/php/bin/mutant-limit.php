<?php

declare(strict_types=1);

// Loaded into every mutant test process by PHP_INI_SCAN_DIR (build/mutant-ini, see the Makefile). When a test
// process hits PHP's memory_limit, PHP exits with status 255, and Infection counts a status above 100 as an error,
// not as a kill. Exiting 1 here makes it a failed test, so the mutant is killed. The address-space limit below holds
// also for a test that sets its own memory_limit, and makes PHP exit 1 itself.

posix_setrlimit(POSIX_RLIMIT_AS, 2 << 30, 2 << 30);

register_shutdown_function(static function (): void {
    $error = error_get_last();
    if ($error !== null && $error['type'] === E_ERROR && str_starts_with($error['message'], 'Allowed memory size of')) {
        exit(1);
    }
});
