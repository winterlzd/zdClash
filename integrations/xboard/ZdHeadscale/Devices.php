<?php

namespace Plugin\ZdHeadscale;

use App\Models\User;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;

final class Devices
{
    public static function enforce(User $user, object $account): void
    {
        $keep = $account->enabled && Plugin::active($user) ? ($user->device_limit ?: PHP_INT_MAX) : 0;
        $list = collect(Control::devices($account))->where('expired', false)->sortBy('id');
        foreach ($list->skip($keep) as $device) {
            Control::request('POST', 'node/'.$device['id'].'/expire', []);
        }
    }

    public static function handle(Request $request, int $id, bool $admin = false): array
    {
        $input = $request->validate([
            'action' => ['required', $admin ? 'in:list,rename,delete,rotate,disable,enable' : 'in:list,rename,delete,register'],
            'authId' => ['required_if:action,register', 'string', 'regex:/^hskey-authreq-[A-Za-z0-9_-]{24}$/D'],
            'device' => 'required_if:action,rename,delete|integer|min:1',
            'name' => ['required_if:action,rename', 'string', 'max:63', 'regex:/^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$/D'],
        ]);
        return Plugin::locked($id, function () use ($id, $input) {
            $user = User::findOrFail($id);
            $account = Plugin::provision($id);
            $action = $input['action'];
            if ($action === 'register') {
                abort_unless(Plugin::active($user) && $account->enabled && $account->key_id, 402);
                self::register($user, $account, $input['authId']);
            } elseif ($action === 'rename' || $action === 'delete') {
                $path = 'node/'.(int)$input['device'];
                $node = Control::request('GET', $path)['node'] ?? [];
                abort_unless(Control::belongs($node, $account), 404);
                if ($action === 'delete') {
                    Control::request('DELETE', $path);
                } else {
                    Control::request('POST', $path.'/rename/'.$input['name']);
                }
            } elseif (in_array($action, ['enable', 'disable', 'rotate'], true)) {
                if ($action !== 'rotate') {
                    $account->enabled = $action === 'enable';
                    DB::table(Plugin::ACCOUNTS)->where('user_id', $id)->update(['enabled' => $account->enabled]);
                }
                $account = Plugin::rotate($account);
                self::enforce($user, $account);
            }
            return [
                'enabled' => (bool)$account->enabled && Plugin::active($user),
                'limit' => (int)$user->device_limit,
                'devices' => Control::devices($account),
            ];
        });
    }

    private static function register(User $user, object $account, string $authId): void
    {
        $key = 'zdhs:registered:'.hash('sha256', $account->user_id.':'.$authId);
        if (Cache::has($key)) {
            return;
        }
        if ($user->device_limit > 0) {
            $live = collect(Control::devices($account))->where('expired', false)->count();
            abort_if($live >= $user->device_limit, 409, '设备数量已达上限');
        }
        $node = Control::request('POST', 'auth/register', [
            'user' => $account->name,
            'authId' => $authId,
        ])['node'] ?? [];
        abort_unless(Control::belongs($node, $account), 503);
        Cache::put($key, true, 600);
    }

    public static function summary(): array
    {
        $nodes = collect(Control::nodes())->groupBy('user.id');
        $accounts = DB::table(Plugin::ACCOUNTS)->get()->keyBy('user_id');
        $rows = User::orderBy('id')->get()->map(function (User $user) use ($accounts, $nodes) {
            $account = $accounts->get($user->id);
            $devices = $account ? Control::devices($account, $nodes->get($account->hs_id, collect())->all()) : [];
            return [
                'id' => $user->id,
                'email' => $user->email,
                'available' => Plugin::active($user),
                'enabled' => (bool)($account->enabled ?? false),
                'hasKey' => !empty($account->key_id),
                'rotatedAt' => $account->rotated_at ?? null,
                'limit' => (int)$user->device_limit,
                'devices' => $devices,
            ];
        });
        return ['accounts' => $rows, 'relays' => Relays::summary()];
    }
}
