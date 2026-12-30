<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

enum StatementType: string
{
    case Standard = 'standard';
    case Simplified = 'simplified';
}
