<?php

namespace Plugin\ZdHeadscale;

use App\Models\User;
use App\Services\Plugin\AbstractPlugin;
use Illuminate\Console\Scheduling\Schedule;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Crypt;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;

require_once __DIR__.'/Control.php';
require_once __DIR__.'/Devices.php';
require_once __DIR__.'/Relays.php';

final class Plugin extends AbstractPlugin
{
    public const ACCOUNTS = 'zd_headscale_accounts';
    public const USAGE = 'zd_headscale_usage';

    public function schedule(Schedule $schedule): void
    {
        $schedule->call([self::class, 'sync'])->name('zd_headscale_sync')
            ->everyMinute()->withoutOverlapping(5);
    }

    public static function active(User $user): bool
    {
        return !$user->banned && $user->group_id && $user->u + $user->d < $user->transfer_enable
            && ($user->expired_at === null || $user->expired_at > time());
    }

    public static function locked(int $id, callable $fn)
    {
        return Cache::lock('zdhs:account:'.$id, 45)->block(5, $fn);
    }

    public static function account(int $id): ?object
    {
        return DB::table(self::ACCOUNTS)->where('user_id', $id)->first();
    }

    public static function provision(int $id): object
    {
        $account = self::account($id);
        if (!$account) {
            $name = 'zd-'.substr(hash_hmac('sha256', (string)$id, config('app.key')), 0, 24);
            $users = Control::request('GET', 'user?name='.$name)['users'] ?? [];
            $owner = collect($users)->firstWhere('name', $name);
            if (!$owner) {
                $owner = Control::request('POST', 'user', ['name' => $name])['user'];
            }
            DB::table(self::ACCOUNTS)->insert(['user_id' => $id, 'hs_id' => $owner['id'], 'name' => $name]);
            $account = self::account($id);
        }
        if ($account->enabled && !$account->key_id) {
            return self::rotate($account);
        }
        return $account;
    }

    public static function rotate(object $account): object
    {
        $row = DB::table(self::ACCOUNTS)->where('user_id', $account->user_id);
        if ($account->key_id) {
            Control::request('DELETE', 'preauthkey?id='.(int)$account->key_id);
            $row->update(['key_id' => null, 'secret' => null]);
        }
        if ($account->enabled) {
            $response = Control::request('POST', 'preauthkey', [
                'user' => (string)$account->hs_id,
                'reusable' => true,
                'ephemeral' => false,
                'expiration' => '9999-12-31T23:59:59Z',
            ]);
            $key = $response['preAuthKey'] ?? null;
            abort_unless(!empty($key['key']) && !empty($key['id']), 503);
            try {
                $row->update(['secret' => Crypt::encryptString($key['key']), 'key_id' => $key['id'], 'rotated_at' => time()]);
            } catch (\Throwable $e) {
                Control::request('DELETE', 'preauthkey?id='.(int)$key['id']);
                throw $e;
            }
        }
        return self::account($account->user_id);
    }

    private static function reconcile(int $id, callable $fn): void
    {
        try {
            self::locked($id, $fn);
        } catch (\Throwable $e) {
            Log::warning('Headscale account sync deferred', ['user' => $id, 'error' => get_class($e)]);
        }
    }

    public static function sync(): void
    {
        $accounts = DB::table(self::ACCOUNTS)->get()->keyBy('user_id');
        $users = User::get(['id', 'group_id', 'banned', 'u', 'd', 'transfer_enable', 'expired_at', 'device_limit'])->keyBy('id');
        $nodes = collect(Control::nodes())->filter(fn($n) => Control::live($n))->groupBy('user.id');
        foreach ($users as $id => $user) {
            $account = $accounts->get($id);
            if (!$account || ($account->enabled && !$account->key_id)) {
                self::reconcile($id, function () use ($id) {
                    $current = User::findOrFail($id);
                    $created = self::provision($id);
                    Devices::enforce($current, $created);
                });
                continue;
            }
            $allowed = self::active($user) && $account->enabled;
            $count = $nodes->get($account->hs_id, collect())->count();
            if ($count && (!$allowed || ($user->device_limit > 0 && $count > $user->device_limit))) {
                self::reconcile($id, fn() => Devices::enforce(User::findOrFail($id), self::account($id)));
            }
        }
        foreach ($accounts->diffKeys($users) as $id => $account) {
            self::reconcile($id, function () use ($account) {
                if (User::find($account->user_id)) {
                    return;
                }
                if ($account->key_id) {
                    Control::request('DELETE', 'preauthkey?id='.(int)$account->key_id);
                }
                foreach (Control::devices($account) as $device) {
                    Control::request('DELETE', 'node/'.$device['id']);
                }
                Control::request('DELETE', 'user/'.$account->hs_id);
                DB::table(self::ACCOUNTS)->where('user_id', $account->user_id)->delete();
            });
        }
        DB::table(self::USAGE)->where('created_at', '<', time() - 30 * 86400)->delete();
    }
}
