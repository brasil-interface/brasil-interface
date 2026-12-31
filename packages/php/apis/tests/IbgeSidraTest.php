<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\BrasilInterfaceApiException;
use BrasilInterface\Apis\Generated\IbgeSidraRegistry;
use BrasilInterface\Apis\Generated\Readers;
use BrasilInterface\Apis\IbgeSidra;
use BrasilInterface\Apis\SidraClassificationFilter;
use BrasilInterface\Apis\SidraQuery;
use PHPUnit\Framework\TestCase;

final class IbgeSidraTest extends TestCase
{
    private const HEADER = '{"NC":"Nível Territorial (Código)","V":"Valor"}';
    private const DIMS = '"D1C":"1","D1N":"B","D2C":"2","D2N":"V","D3C":"2023","D3N":"2023"';

    private const ROUTER = <<<'PHP'
        <?php
        $dir = getenv('BI_SIDRA_DIR');
        $body = file_get_contents($dir . '/body.json');
        header('Content-Type: application/json');
        echo $body;
        PHP;

    private static string $dir = '';
    private static string $base = '';

    /** @var resource|null */
    private static $server = null;

    public static function setUpBeforeClass(): void
    {
        self::$dir = sys_get_temp_dir() . '/bi-sidra-' . bin2hex(random_bytes(6));
        mkdir(self::$dir);
        file_put_contents(self::$dir . '/router.php', self::ROUTER);
        $probe = stream_socket_server('tcp://127.0.0.1:0');
        if ($probe === false) {
            self::fail('no loopback port');
        }
        $port = (int) parse_url((string) stream_socket_get_name($probe, false), PHP_URL_PORT);
        fclose($probe);
        self::$base = 'http://127.0.0.1:' . $port;
        $server = proc_open(
            [PHP_BINARY, '-S', '127.0.0.1:' . $port, self::$dir . '/router.php'],
            [0 => ['file', '/dev/null', 'r'], 1 => ['file', '/dev/null', 'w'], 2 => ['file', '/dev/null', 'w']],
            $pipes,
            null,
            ['BI_SIDRA_DIR' => self::$dir],
        );
        if ($server === false) {
            self::fail('the loopback server did not start');
        }
        self::$server = $server;
        for ($i = 0; $i < 100; $i++) {
            $conn = @fsockopen('127.0.0.1', $port);
            if ($conn !== false) {
                fclose($conn);

                return;
            }
            usleep(50000);
        }
        self::fail('the loopback server did not start');
    }

    public static function tearDownAfterClass(): void
    {
        if (self::$server !== null) {
            proc_terminate(self::$server);
            proc_close(self::$server);
            self::$server = null;
        }
        @unlink(self::$dir . '/body.json');
        @unlink(self::$dir . '/router.php');
        @rmdir(self::$dir);
    }

    public function testValidationErrors(): void
    {
        $tooMany = array_map(
            static fn(int $i): SidraClassificationFilter => new SidraClassificationFilter((string) $i, 'all'),
            range(1, 11),
        );
        $cases = [
            [new SidraQuery("\xC3", '1', 'all', '214', '2023'), 'table'],
            [new SidraQuery(\str_repeat('1', 257), '1', 'all', '214', '2023'), 'table'],
            [new SidraQuery('  ', '1', 'all', '214', '2023'), 'table'],
            [new SidraQuery('abc', '1', 'all', '214', '2023'), 'table'],
            [new SidraQuery('1612', '1', 'all', '214', '2023', $tooMany), 'classifications'],
            [new SidraQuery('1612', '1', 'all', '214', '2023', [new SidraClassificationFilter('x', 'all')]), 'id'],
        ];

        foreach ($cases as [$query, $field]) {
            try {
                IbgeSidra::query($query);
                self::fail("expected exception for {$field}");
            } catch (BrasilInterfaceApiException $e) {
                self::assertSame(ApiErrorKind::InvalidArgument, $e->kind);
                self::assertSame($field, $e->field);
            }
        }
    }

    public function testRegistryAndReaderErrors(): void
    {
        $call = IbgeSidraRegistry::calls()['ibgeSidra.query'];
        $base = (object) [
            'table' => '1612',
            'territoryLevel' => '1',
            'territory' => 'all',
            'variable' => '214',
            'period' => '2023',
            'classifications' => ['bad'],
        ];
        $checks = [
            static fn(): mixed => $call(['bad'], []),
            static fn(): mixed => $call([$base], []),
            static fn(): mixed => Readers::requiredField('ibgeSidra.query', ['table' => 123], 'table', 'ibgeSidra.R1'),
            static fn(): mixed => Readers::optionalField('ibgeSidra.query', ['x' => 81], 'x', 'ibgeSidra.R1'),
        ];

        foreach ($checks as $fn) {
            try {
                $fn();
                self::fail('expected InvalidArgument');
            } catch (BrasilInterfaceApiException $e) {
                self::assertSame(ApiErrorKind::InvalidArgument, $e->kind);
            }
        }
    }

    public function testRejectsMalformedUpstreamShapesAndSortsClassifications(): void
    {
        $valid = new SidraQuery('1612', '1', 'all', '214', '2023');
        $bodies = [
            '{}',
            '[{"NC":"Nível Territorial (Código)","V":"Valor","D4N":123}]',
            '[' . self::HEADER . ',1]',
            '[' . self::HEADER . ',{"NC":"1","NN":"B","V":"a",' . self::DIMS . '}]',
            '[' . self::HEADER . ',{"NC":"1","NN":"B","V":"AB",' . self::DIMS . '}]',
            '[' . self::HEADER . ',{"NC":1,"NN":"B","V":"1",' . self::DIMS . '}]',
            '[' . self::HEADER . ',{"NC":"1","NN":"B","MC":1,"V":"1",' . self::DIMS . '}]',
        ];

        foreach ($bodies as $body) {
            file_put_contents(self::$dir . '/body.json', $body);
            try {
                IbgeSidra::query($valid, baseUrl: self::$base);
                self::fail("expected Upstream for {$body}");
            } catch (BrasilInterfaceApiException $e) {
                self::assertSame(ApiErrorKind::Upstream, $e->kind);
            }
        }

        $multi = '[{"NC":"Nível Territorial (Código)","V":"Valor","D10N":"Dez","D4N":"Sexo","D2N":"Var"},'
            . '{"NC":"1","NN":"B","V":"10.00",' . self::DIMS . ',"D4C":"4","D4N":"Homens","D10C":"1","D10N":"Um"}]';
        file_put_contents(self::$dir . '/body.json', $multi);
        $rows = IbgeSidra::query($valid, baseUrl: self::$base);
        self::assertSame(['Sexo', 'Dez'], array_map(static fn($c) => $c->classification, $rows[0]->classifications));
        self::assertNull(Readers::optionalField('ibgeSidra.query', [], 'x', 'ibgeSidra.R1'));
        self::assertSame('a', Readers::optionalField('ibgeSidra.query', ['x' => 'a'], 'x', 'ibgeSidra.R1'));
    }
}
