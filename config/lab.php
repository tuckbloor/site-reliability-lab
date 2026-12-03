<?php

return [
    'operator_ids' => env('LAB_OPERATOR_IDS', ''),
    'powershell' => env('LAB_POWERSHELL', 'pwsh.exe'),
    'probe_url' => env('LAB_PROBE_URL', 'http://127.0.0.1:38080/ready'),
    'monitor_host' => env('LAB_MONITOR_HOST', '127.0.0.1'),
    'monitor_password_file' => env('LAB_MYSQL_MONITOR_PASSWORD_FILE', base_path('infrastructure/local/mysql/monitor-password')),
    'instance' => env('APP_INSTANCE', 'local'),
];
