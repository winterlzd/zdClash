<?php

namespace App\Services\Plugin {
    abstract class AbstractPlugin {}
}

namespace App\Models {
    final class User
    {
        public bool $banned = false;
        public ?int $group_id = 1;
        public int $transfer_enable = 4096;
        public int $u = 0;
        public int $d = 0;
        public ?int $expired_at = null;
    }
}

namespace {
    use App\Models\User;
    use Plugin\ZdHeadscale\Control;
    use Plugin\ZdHeadscale\Plugin;

    require __DIR__.'/../ZdHeadscale/Plugin.php';

    function check(bool $ok): void
    {
        if (!$ok) {
            throw new RuntimeException('Headscale isolation or quota check failed');
        }
    }

    $user = new User();
    check(Plugin::active($user));
    foreach (['banned' => true, 'group_id' => null, 'expired_at' => time() - 1, 'u' => 4096] as $key => $value) {
        $invalid = clone $user;
        $invalid->{$key} = $value;
        check(!Plugin::active($invalid));
    }
    $user->u = 1024;
    $user->d = 3072;
    check(!Plugin::active($user));

    $owner = (object)['hs_id' => 1];
    $node = [
        'id' => '7', 'user' => ['id' => '1'], 'name' => 'phone', 'givenName' => 'mobile',
        'nodeKey' => 'nodekey:hidden', 'ipAddresses' => ['100.64.0.5'], 'online' => true,
        'expiry' => '0001-01-01T00:00:00Z',
    ];
    $nodes = [
        $node,
        ['id' => '8', 'user' => ['id' => '2']] + $node,
        ['id' => '9', 'tags' => ['tag:infra']] + $node,
        ['id' => '10', 'expiry' => '2000-01-01T00:00:00Z'] + $node,
    ];
    $visible = Control::devices($owner, $nodes);
    check(array_column($visible, 'id') === [7, 10]);
    check(array_column($visible, 'expired') === [false, true]);
    check($visible[0]['name'] === 'mobile');
    check(!isset($visible[0]['nodeKey']) && !isset($visible[0]['user']));
    check(Control::devices((object)['hs_id' => 3], $nodes) === []);
}
