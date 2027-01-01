<?php

namespace Plugin\ZdHeadscale;

final class Control
{
    public static function file(string $name): string
    {
        return base_path('.docker/.data/zd-headscale/'.$name);
    }

    public static function secret(string $name): string
    {
        $path = self::file($name);
        $value = is_readable($path) ? trim(file_get_contents($path)) : '';
        abort_unless(strlen($value) === 64, 503);
        return $value;
    }

    public static function request(string $method, string $path, ?array $data = null): array
    {
        $ch = curl_init('http://localhost/api/v1/'.$path);
        $opts = [
            CURLOPT_UNIX_SOCKET_PATH => self::file('control.sock'),
            CURLOPT_CUSTOMREQUEST => $method,
            CURLOPT_HTTPHEADER => ['Accept: application/json', 'Content-Type: application/json'],
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_FOLLOWLOCATION => false,
            CURLOPT_PROXY => '',
            CURLOPT_CONNECTTIMEOUT_MS => 1000,
            CURLOPT_TIMEOUT_MS => 4000,
        ];
        if ($data !== null) {
            $opts[CURLOPT_POSTFIELDS] = json_encode($data, JSON_THROW_ON_ERROR);
        }
        curl_setopt_array($ch, $opts);
        $body = curl_exec($ch);
        $status = curl_getinfo($ch, CURLINFO_HTTP_CODE);
        if ($method === 'DELETE' && $status === 404) {
            return [];
        }
        if ($status < 200 || $status >= 300 || $body === false) {
            if ($path === 'auth/register' && in_array($status, [400, 404, 409, 410], true)) {
                abort(410, '注册请求已失效');
            }
            if ($status === 404 && str_starts_with($path, 'node/')) {
                abort(404);
            }
            abort(503, 'Headscale 请求失败');
        }
        $result = json_decode($body, true);
        abort_unless(is_array($result), 503);
        return $result;
    }

    public static function nodes(): array
    {
        return self::request('GET', 'node')['nodes'] ?? [];
    }

    public static function live(array $node): bool
    {
        $expiry = $node['expiry'] ?? null;
        return !$expiry || str_starts_with($expiry, '0001-') || strtotime($expiry) > time();
    }

    public static function belongs(array $node, object $account): bool
    {
        return (int)($node['user']['id'] ?? 0) === (int)$account->hs_id && empty($node['tags']);
    }

    public static function devices(object $account, ?array $nodes = null): array
    {
        $list = [];
        foreach ($nodes ?? self::nodes() as $node) {
            if (!self::belongs($node, $account)) {
                continue;
            }
            $list[] = [
                'id' => (int)$node['id'],
                'name' => $node['givenName'] ?: $node['name'],
                'addresses' => $node['ipAddresses'] ?? [],
                'online' => (bool)($node['online'] ?? false),
                'expired' => !self::live($node),
                'lastSeen' => $node['lastSeen'] ?? null,
            ];
        }
        return $list;
    }
}
