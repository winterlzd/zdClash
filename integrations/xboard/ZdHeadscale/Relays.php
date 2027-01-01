<?php

namespace Plugin\ZdHeadscale;

use App\Models\Server;
use App\Models\User;
use App\Jobs\StatServerJob;
use App\Jobs\StatUserJob;
use App\Jobs\TrafficFetchJob;
use App\Services\Plugin\HookManager;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;

final class Relays
{
    private static function settings(): array
    {
        return json_decode(file_get_contents(Control::file('relays.json')), true, flags: JSON_THROW_ON_ERROR);
    }

    public static function handle(Request $request): array
    {
        $region = (int)$request->header('X-Zd-Region');
        $ts = (int)$request->header('X-Zd-Time');
        $config = self::settings();
        $peer = $config['regions'][$region] ?? null;
        abort_unless($peer && $request->header('X-Zd-Source') === $peer['source'] && abs(time() - $ts) <= 90, 403);
        $sign = hash_hmac('sha256', $region."\n".$ts."\n".$request->getContent(), Control::secret('relay-'.$region));
        abort_unless(hash_equals($sign, (string)$request->header('X-Zd-Signature')), 403);
        if ($request->input('action') === 'sync') {
            $snapshot = self::snapshot($config['routes']);
            Cache::put('zdhs:relay:'.$region, ['at' => time(), 'connections' => max(0, (int)$request->input('connections'))], 600);
            return $snapshot;
        }
        $input = $request->validate([
            'action' => 'required|in:usage',
            'batch' => ['required', 'string', 'regex:/^[a-f0-9]{32}$/D'],
            'via' => 'required|integer|min:1',
            'items' => 'required|array|max:512',
            'items.*.user' => 'required|integer|min:1|distinct',
            'items.*.up' => 'required|integer|min:0|max:1099511627776',
            'items.*.down' => 'required|integer|min:0|max:1099511627776',
        ]);
        abort_unless(in_array($input['via'], array_merge(...array_values($config['routes'])), true), 422);
        return self::charge($region, $input);
    }

    public static function snapshot(array $routes): array
    {
        $accounts = DB::table(Plugin::ACCOUNTS)->where('enabled', true)->whereNotNull('key_id')->get()->keyBy('hs_id');
        $users = User::whereIn('id', $accounts->pluck('user_id'))->get()->keyBy('id');
        $servers = Server::whereIn('id', array_merge(...array_values($routes)))->get()->keyBy('id');
        $sources = $groups = [];
        foreach ($routes as $ip => $ids) {
            $pool = $servers->only($ids)->filter(fn($s) => $s->show && $s->enabled !== false);
            if ($pool->isEmpty() || $pool->map(fn($s) => $s->getCurrentRate())->unique()->count() !== 1) {
                continue;
            }
            $via = $pool->first()->id;
            $sources[$ip] = $via;
            $groups[$via] = $pool->pluck('group_ids')->flatten()->map(fn($g) => (int)$g)->all();
        }
        $members = $counts = [];
        foreach (collect(Control::nodes())->sortBy('id') as $node) {
            $hs = (int)($node['user']['id'] ?? 0);
            $account = $accounts->get($hs);
            $user = $account ? $users->get($account->user_id) : null;
            if (!$user || !Plugin::active($user) || !Control::live($node) || !Control::belongs($node, $account)) {
                continue;
            }
            $counts[$hs] = ($counts[$hs] ?? 0) + 1;
            if ($user->device_limit > 0 && $counts[$hs] > $user->device_limit) {
                continue;
            }
            $eligible = array_keys(array_filter($groups, fn($g) => in_array((int)$user->group_id, $g, true)));
            $members[$node['nodeKey']] = ['user' => $hs, 'via' => $eligible];
        }
        return ['sources' => (object)$sources, 'members' => (object)$members];
    }

    private static function charge(int $region, array $input): array
    {
        $batch = $region.'-'.$input['batch'];
        return DB::transaction(function () use ($region, $input, $batch) {
            $inserted = DB::table(Plugin::USAGE)->insertOrIgnore([
                'batch' => $batch, 'region' => $region, 'created_at' => time(),
                'upload' => array_sum(array_column($input['items'], 'up')),
                'download' => array_sum(array_column($input['items'], 'down')),
            ]);
            if (!$inserted) {
                return ['accepted' => true];
            }
            $ids = DB::table(Plugin::ACCOUNTS)->whereIn('hs_id', array_column($input['items'], 'user'))->pluck('user_id', 'hs_id');
            $bytes = [];
            foreach ($input['items'] as $item) {
                if ($id = $ids->get($item['user'])) {
                    $bytes[$id] = [$item['up'], $item['down']];
                }
            }
            if ($bytes) {
                $via = Server::findOrFail($input['via']);
                // The proxy charged once. Commit the second copy and its receipt together.
                $via->rate = $via->getCurrentRate();
                $data = HookManager::filter('traffic.process.before', [$via->toArray(), $via->type, $bytes]);
                [$server, $protocol, $data] = HookManager::filter('traffic.before_process', $data);
                if ($data) {
                    (new TrafficFetchJob($server, $data, $protocol, strtotime('today')))->handle();
                    (new StatUserJob($server, $data, $protocol, 'd'))->handle();
                    (new StatServerJob($server, $data, $protocol, 'd'))->handle();
                }
            }
            return ['accepted' => true];
        }, 3);
    }

    public static function summary(): array
    {
        $totals = DB::table(Plugin::USAGE)->where('created_at', '>=', time() - 86400)->groupBy('region')
            ->selectRaw('region, sum(upload + download) as bytes')->pluck('bytes', 'region');
        $result = [];
        foreach (self::settings()['regions'] as $id => $peer) {
            $info = Cache::get('zdhs:relay:'.$id, []);
            $result[] = [
                'name' => $peer['name'], 'host' => $peer['host'], 'bytes' => (int)$totals->get($id, 0),
                'seen' => $info['at'] ?? 0, 'connections' => $info['connections'] ?? 0,
            ];
        }
        return $result;
    }
}
