<?php

declare(strict_types=1);

namespace BrasilInterface\Internal;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\ErrorKind;

/**
 * Reads the JSON body of a Pix API notification (pixPayment.R5, pixAutomatic.R14). Every wrong shape is invalid_input. Fields that
 * are not read are ignored. Internal: the notice readers use it, nothing else does.
 */
final class PixBody
{
    private const AMOUNT = '/\A[0-9]{1,10}\.[0-9]{2}\z/'; // an amount in reais of a notice: 1 to 10 digits, a point, two places
    private const DEPTH = 64; // deeper nesting is invalid_input
    private const MAX_CODE_POINTS = 1000000; // the cap of the body, in place of C-NORM-8

    public function __construct(
        private readonly string $fn,
        private readonly string $rule,
    ) {}

    /** The invalid_input error of a body or field, under `$rule` or the rule of this reader. */
    public function bad(string $what, ?string $rule = null): BrasilInterfaceException
    {
        return new BrasilInterfaceException(ErrorKind::InvalidInput, $this->fn, "{$this->fn}: bad {$what}", rule: $rule ?? $this->rule);
    }

    /**
     * The JSON object of a body. Text that is not JSON (RFC 8259), that nests deeper than 64 levels, is not UTF-8 or has more than
     * 1,000,000 code points is invalid_input. Objects are read as objects, so `{}` and `[]` stay apart.
     */
    public function parse(string $body): \stdClass
    {
        if (\mb_strlen($body, 'UTF-8') > self::MAX_CODE_POINTS) {
            throw $this->bad('body');
        }
        try {
            $value = \json_decode($body, false, self::DEPTH, \JSON_THROW_ON_ERROR);
        } catch (\JsonException) {
            throw $this->bad('body');
        }

        return $this->object($value, 'body');
    }

    /** `$value` when it is a JSON object: not a list, a string or a number. */
    public function object(mixed $value, string $what): \stdClass
    {
        if (!$value instanceof \stdClass) {
            throw $this->bad($what);
        }

        return $value;
    }

    /** The object in field `$name`, or an empty one when the field is absent or null. */
    public function child(\stdClass $node, string $name): \stdClass
    {
        $value = $node->{$name} ?? null;

        return $value === null ? new \stdClass() : $this->object($value, $name);
    }

    /**
     * The objects of the list in field `$name`, or null when the field is absent. A value that is not a JSON list breaks `$rule`,
     * or the rule of this reader.
     *
     * @return list<\stdClass>|null
     */
    public function list(\stdClass $node, string $name, ?string $rule = null): ?array
    {
        $value = $node->{$name} ?? null;
        if ($value === null) {
            return null;
        }
        if (!\is_array($value)) {
            throw $this->bad($name, $rule);
        }

        return \array_values(\array_map(fn(mixed $item): \stdClass => $this->object($item, $name), $value));
    }

    /** The text in field `$name`, or null when the field is absent or null. Empty text or a value that is not text is invalid_input. */
    public function optional(\stdClass $node, string $name): ?string
    {
        $value = $node->{$name} ?? null;
        if ($value === null) {
            return null;
        }
        if (!\is_string($value) || $value === '') {
            throw $this->bad($name);
        }

        return $value;
    }

    /** The text in field `$name`. An absent field is invalid_input too. */
    public function text(\stdClass $node, string $name): string
    {
        return $this->optional($node, $name) ?? throw $this->bad($name);
    }

    /** An amount in reais in field `$name`, as it came, or null when the field is absent. */
    public function optionalAmount(\stdClass $node, string $name): ?string
    {
        $value = $this->optional($node, $name);

        return $value === null ? null : $this->checkAmount($name, $value);
    }

    /** An amount in reais in field `$name`, as it came. An absent field is invalid_input too. */
    public function amount(\stdClass $node, string $name): string
    {
        return $this->checkAmount($name, $this->text($node, $name));
    }

    private function checkAmount(string $name, string $value): string
    {
        if (\preg_match(self::AMOUNT, $value) !== 1) {
            throw $this->bad($name);
        }

        return $value;
    }
}
