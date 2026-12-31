<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

use BrasilInterface\Apis\Internal\Client;
use BrasilInterface\Apis\Internal\ClientCertificate;
use BrasilInterface\Apis\Internal\DocumentNumbers;
use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\ReceivedDocuments;
use BrasilInterface\Apis\Internal\Xml;
use Dom\Element;

/**
 * The invoices (NF-e) and events the tax authority keeps for a company (receivedInvoice.R1 to R10). They come from
 * `NFeDistribuicaoDFe`, which needs the company's own ICP-Brasil certificate.
 *
 * `baseUrl` is only for a fake server, `https://127.0.0.1:<port>/`, and needs `serverCaPem`, the only root trusted for it.
 */
final class ReceivedInvoice
{
    /** The address and the `tpAmb` of each environment (receivedInvoice.R1). */
    private const ENVIRONMENTS = [
        'production' => ['https://www1.nfe.fazenda.gov.br', '1'],
        'test' => ['https://hom1.nfe.fazenda.gov.br', '2'],
    ];
    private const PATH = '/NFeDistribuicaoDFe/NFeDistribuicaoDFe.asmx';
    private const FAKE_SERVER = '/\Ahttps:\/\/127\.0\.0\.1:[1-9][0-9]{0,4}\/\z/';
    private const SOAP = 'http://schemas.xmlsoap.org/soap/envelope/';
    private const WSDL = 'http://www.portalfiscal.inf.br/nfe/wsdl/NFeDistribuicaoDFe';
    private const HEADERS = [
        'accept: text/xml',
        'content-type: text/xml; charset=utf-8',
        // SOAP 1.1, section 6.1.1, wants this header.
        'soapaction: "' . self::WSDL . '/nfeDistDFeInteresse"',
    ];
    private const STATE = '/\A(?:1[1-7]|2[1-9]|3[1235]|4[123]|5[0123])\z/';
    private const NSU = '/\A[0-9]{1,15}\z/';
    private const PAGE_SIZE = 50;
    private const MAX_REPLY = 16 * Http::MEBIBYTE;
    private const HOUR = 3600;
    private const AUTH = '/\A(?:28[0-6]|47[23]|593)\z/';
    private const BAD_KEY = '/\A(?:236|61[4-9]|632|64[01]|65[34])\z/';
    /** What a reply has at most once, with cStat and what is around it (receivedInvoice.R6). */
    private const ONCE = ['ultNSU', 'maxNSU', 'loteDistDFeInt'];

    /**
     * The next documents after an NSU, at most 50.
     *
     * Keep `lastNsu` and send it as the next `afterNsu`. When `hasMore` is false, wait one hour: a call before that, or out of
     * order, blocks the CNPJ for one hour, and each call during the block starts the hour again. After 60 days without a call
     * for a CPF or a base CNPJ (its first 8 characters) the service stops giving it NSU, and what comes until the next call
     * never gets one (receivedInvoice.R7).
     *
     * @throws BrasilInterfaceApiException on a bad argument, a network failure, or a reply that is an error
     */
    public static function listSince(
        #[\SensitiveParameter]
        ReceivedInvoiceListSinceRequest $request,
        ?string $baseUrl = null,
        #[\SensitiveParameter]
        ?string $serverCaPem = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): ReceivedInvoicePage {
        $fn = 'receivedInvoice.listSince';
        [$client, $roots] = self::optionsOf($fn, $baseUrl, $serverCaPem, $timeout, $userAgent);
        $query = static fn(): string => '<distNSU><ultNSU>' . self::nsuOf($fn, 'afterNsu', $request->afterNsu ?? '0') . '</ultNSU></distNSU>';
        [$answer, $documents] = self::ask($client, $roots, $request, 'afterNsu', $query);
        $last = self::replyNsu($fn, $answer, 'ultNSU');
        $max = self::replyNsu($fn, $answer, 'maxNSU');

        // Only a 138 has documents: after a 137 the caller waits, whatever its numbers.
        return new ReceivedInvoicePage($documents, $last, $max, $documents !== [] && \strcmp(self::padded($last), self::padded($max)) < 0);
    }

    /**
     * The document of one NSU, or null. The options are the ones of listSince.
     *
     * The service allows 20 calls an hour: count the ones of getByNsu and getByKey together (receivedInvoice.R7).
     *
     * @throws BrasilInterfaceApiException on a bad argument, a network failure, or a reply that is an error
     */
    public static function getByNsu(
        #[\SensitiveParameter]
        ReceivedInvoiceGetByNsuRequest $request,
        ?string $baseUrl = null,
        #[\SensitiveParameter]
        ?string $serverCaPem = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): ?ReceivedDocument {
        $fn = 'receivedInvoice.getByNsu';
        [$client, $roots] = self::optionsOf($fn, $baseUrl, $serverCaPem, $timeout, $userAgent);
        $query = static fn(): string => '<consNSU><NSU>' . self::nsuOf($fn, 'nsu', $request->nsu) . '</NSU></consNSU>';
        $document = self::ask($client, $roots, $request, 'nsu', $query)[1][0] ?? null;
        $nsu = $document?->nsu;
        // Compared as numbers, with no limit of digits.
        if ($nsu !== null && (\preg_match('/\A[0-9]++\z/', $nsu) !== 1 || \ltrim($nsu, '0') !== \ltrim($request->nsu, '0'))) {
            throw self::badShape($fn);
        }

        return $document;
    }

    /**
     * The invoice of one key, or null. The options are the ones of listSince.
     *
     * The service allows 20 calls an hour: count the ones of getByNsu and getByKey together (receivedInvoice.R7).
     *
     * @throws BrasilInterfaceApiException on a bad argument, a network failure, or a reply that is an error
     */
    public static function getByKey(
        #[\SensitiveParameter]
        ReceivedInvoiceGetByKeyRequest $request,
        ?string $baseUrl = null,
        #[\SensitiveParameter]
        ?string $serverCaPem = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): ?ReceivedDocument {
        $fn = 'receivedInvoice.getByKey';
        [$client, $roots] = self::optionsOf($fn, $baseUrl, $serverCaPem, $timeout, $userAgent);
        $query = static fn(): string => '<consChNFe><chNFe>' . self::keyOf($fn, $request->key) . '</chNFe></consChNFe>';
        $document = self::ask($client, $roots, $request, 'key', $query)[1][0] ?? null;
        if ($document?->key !== null && $document->key !== DocumentNumbers::nfeKeyOf($request->key)) {
            throw self::badShape($fn);
        }

        return $document;
    }

    /**
     * The client, and the roots of the fake server when it is the one to ask (receivedInvoice.R1).
     *
     * @return array{Client, ?non-empty-list<string>}
     */
    private static function optionsOf(string $fn, ?string $baseUrl, #[\SensitiveParameter] ?string $serverCaPem, int|float $timeout, ?string $userAgent): array
    {
        $rule = 'receivedInvoice.R1';
        // Without baseUrl the address is the one of the environment, a field, checked after these.
        $client = Http::client($fn, self::ENVIRONMENTS['production'][0], $baseUrl, $timeout, $userAgent);
        if ($baseUrl !== null && \preg_match(self::FAKE_SERVER, $baseUrl) !== 1) {
            throw BrasilInterfaceApiException::badArgument($fn, 'baseUrl', $rule, 'baseUrl must be https://127.0.0.1:<port>/');
        }
        if (\is_null($baseUrl) !== \is_null($serverCaPem)) {
            throw BrasilInterfaceApiException::badArgument($fn, 'serverCaPem', $rule, 'baseUrl and serverCaPem go together');
        }

        return [$client, $serverCaPem === null ? null : ClientCertificate::certificatesOf($fn, 'serverCaPem', $rule, $serverCaPem)];
    }

    /**
     * Checks the fields in their order, sends one query and reads the reply (receivedInvoice.R3, R4, R6).
     *
     * @param ?non-empty-list<string> $roots
     * @param \Closure(): string      $query checks its field and gives its element
     * @return array{Element, list<ReceivedDocument>} the retDistDFeInt, and its documents: none for 137 and 217
     */
    private static function ask(Client $client, ?array $roots, #[\SensitiveParameter] ReceivedInvoiceRequest $request, string $field, \Closure $query): array
    {
        $fn = $client->fn;
        $certificates = ClientCertificate::certificatesOf($fn, 'certificatePem', 'receivedInvoice.R2', $request->certificatePem);
        $key = ClientCertificate::keyOf($fn, $request->privateKeyPem);
        $company = self::taxIdXml($fn, $request->taxId);
        $asked = $query();
        [$root, $code] = self::ENVIRONMENTS[$request->environment ?? 'production']
            ?? throw BrasilInterfaceApiException::badArgument($fn, 'environment', 'receivedInvoice.R1', 'environment must be production or test');
        $state = self::stateXml($fn, $request->stateCode);
        // It needs two fields, so it comes after all of them (C-SIG-12).
        $tls = ClientCertificate::curlOptions($fn, $certificates, $key, $roots);
        if ($roots === null) {
            $client = new Client($fn, $root, $client->timeoutMs, $client->userAgent, $client->numberKey);
        }
        // Every value here has passed a pattern of digits and capital letters: none needs an escape.
        $body = '<?xml version="1.0" encoding="utf-8"?><soap:Envelope xmlns:soap="' . self::SOAP . '"><soap:Body>'
            . '<nfeDistDFeInteresse xmlns="' . self::WSDL . '"><nfeDadosMsg>'
            . '<distDFeInt xmlns="' . ReceivedDocuments::NFE . "\" versao=\"1.01\"><tpAmb>{$code}</tpAmb>{$state}{$company}{$asked}</distDFeInt>"
            . '</nfeDadosMsg></nfeDistDFeInteresse></soap:Body></soap:Envelope>';
        $reply = Http::send($client, self::PATH, self::MAX_REPLY, $body, curl: [CURLOPT_HTTPHEADER => self::HEADERS] + $tls);
        if ($reply->status !== 200) {
            throw self::upstream($fn, "HTTP {$reply->status}");
        }

        return self::read($fn, $field, $reply->body);
    }

    /**
     * The answer in a SOAP reply and its documents, or its error (receivedInvoice.R5, R6).
     *
     * @return array{Element, list<ReceivedDocument>}
     */
    private static function read(string $fn, string $field, #[\SensitiveParameter] string $text): array
    {
        $root = Xml::rootOf($text);
        if ($root?->localName !== 'Envelope' || $root->namespaceURI !== self::SOAP) {
            throw self::badShape($fn);
        }
        $body = Xml::elementAt($root, self::SOAP, 'Body');
        $result = Xml::elementAt($body, self::WSDL, 'nfeDistDFeInteresseResponse', 'nfeDistDFeInteresseResult');
        $answer = Xml::elementAt($result, ReceivedDocuments::NFE, 'retDistDFeInt');
        $status = (string) ReceivedDocuments::textAt($answer, 'cStat');
        if ($answer === null || \preg_match('/\A[0-9]{3}\z/', $status) !== 1) {
            throw self::badShape($fn);
        }
        $twice = static fn(string $name): bool => \count(Xml::childrenOf($answer, ReceivedDocuments::NFE, $name)) > 1;
        // A 656 counts whatever else is wrong: the caller must wait.
        if ($status !== '656' && \array_any(self::ONCE, $twice)) {
            throw self::badShape($fn);
        }
        // A list has no "none", and it sends no key, so a 217 there is no answer to it.
        if ($status === '137' || ($status === '217' && $field !== 'afterNsu')) {
            return [$answer, []];
        }
        if ($status !== '138') {
            // A caller who lost the position starts again from the one of a 656 (NT, 3.11.4.1).
            throw self::refusal($fn, $field, $status, $field === 'afterNsu' ? self::positionAt($answer, 'ultNSU') : '');
        }
        $batch = Xml::elementAt($answer, ReceivedDocuments::NFE, 'loteDistDFeInt');
        $zipped = $batch === null ? [] : Xml::childrenOf($batch, ReceivedDocuments::NFE, 'docZip');
        if ($zipped === [] || \count($zipped) > ($field === 'afterNsu' ? self::PAGE_SIZE : 1)) {
            throw self::badShape($fn);
        }

        return [$answer, \array_map(static fn(Element $each): ReceivedDocument => ReceivedDocuments::documentOf($each), $zipped)];
    }

    /** The error of a cStat, in our own words: the ones of the server may quote the request (receivedInvoice.R6). */
    private static function refusal(string $fn, string $field, string $status, #[\SensitiveParameter] string $last): BrasilInterfaceApiException
    {
        $rule = 'receivedInvoice.R6';
        $badInput = static fn(string $field, string $what): BrasilInterfaceApiException
            => new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: cStat {$status}: {$what}", rule: $rule, field: $field);
        if ($status === '656') {
            $known = \preg_match(self::NSU, $last) === 1 ? "; the last NSU is {$last}" : '';

            return new BrasilInterfaceApiException(ApiErrorKind::RateLimited, $fn, "{$fn}: cStat 656: too many queries, wait one hour{$known}", rule: $rule, retryAfter: self::HOUR);
        }
        if (\preg_match(self::AUTH, $status) === 1) {
            return new BrasilInterfaceApiException(ApiErrorKind::Auth, $fn, "{$fn}: cStat {$status}: the certificate was refused", rule: $rule);
        }
        if ($status === '489' || $status === '490') {
            return $badInput('taxId', 'the taxId was refused');
        }
        // A code about an argument that the function does not have is no answer to it.
        if ($status === '589' && $field !== 'key') {
            return $badInput($field, 'the NSU is over the last one');
        }
        if ($field === 'key' && \preg_match(self::BAD_KEY, $status) === 1) {
            return $badInput($field, 'no invoice is given for this key');
        }

        return self::upstream($fn, "cStat {$status}: the query was refused");
    }

    private static function upstream(string $fn, string $what): BrasilInterfaceApiException
    {
        return new BrasilInterfaceApiException(ApiErrorKind::Upstream, $fn, "{$fn}: {$what}", rule: 'receivedInvoice.R6');
    }

    private static function badShape(string $fn): BrasilInterfaceApiException
    {
        return self::upstream($fn, 'the reply does not have the expected shape');
    }

    /** The CNPJ or CPF element (receivedInvoice.R3). */
    private static function taxIdXml(string $fn, #[\SensitiveParameter] string $taxId): string
    {
        $cnpj = DocumentNumbers::cnpjOf($taxId);
        // The check digits of an all-zero CNPJ are right, but no company has it.
        if ($cnpj !== null && $cnpj !== '00000000000000') {
            return "<CNPJ>{$cnpj}</CNPJ>";
        }
        $cpf = DocumentNumbers::cpfOf($taxId);

        return $cpf === null
            ? throw new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: taxId is not a valid CNPJ or CPF", rule: 'receivedInvoice.R3', field: 'taxId')
            : "<CPF>{$cpf}</CPF>";
    }

    /** The cUFAutor element, or nothing without a state (receivedInvoice.R3). */
    private static function stateXml(string $fn, ?string $stateCode): string
    {
        if ($stateCode === null) {
            return '';
        }

        return \preg_match(self::STATE, $stateCode) === 1
            ? "<cUFAutor>{$stateCode}</cUFAutor>"
            : throw BrasilInterfaceApiException::badArgument($fn, 'stateCode', 'receivedInvoice.R3', 'stateCode must be the IBGE code of a state');
    }

    /** An NSU with its 15 digits (receivedInvoice.R3). */
    private static function nsuOf(string $fn, string $field, string $value): string
    {
        return \preg_match(self::NSU, $value) === 1
            ? self::padded($value)
            : throw BrasilInterfaceApiException::badArgument($fn, $field, 'receivedInvoice.R3', "{$field} must be text of 1 to 15 digits");
    }

    /** An NF-e key of model 55 (receivedInvoice.R3). */
    private static function keyOf(string $fn, string $value): string
    {
        $key = DocumentNumbers::nfeKeyOf($value);

        return $key !== null && \substr($key, 20, 2) === '55'
            ? $key
            : throw new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: key is not a valid key of model 55", rule: 'receivedInvoice.R3', field: 'key');
    }

    private static function padded(string $nsu): string
    {
        return \str_pad($nsu, 15, '0', \STR_PAD_LEFT);
    }

    /** The text of an NSU of the reply, without the XML spaces around it (receivedInvoice.R6). */
    private static function positionAt(#[\SensitiveParameter] Element $answer, string $name): string
    {
        return \trim((string) ReceivedDocuments::textAt($answer, $name), " \t\r\n");
    }

    /** An NSU of the reply, or upstream. */
    private static function replyNsu(string $fn, #[\SensitiveParameter] Element $answer, string $name): string
    {
        $nsu = self::positionAt($answer, $name);

        return \preg_match(self::NSU, $nsu) === 1 ? $nsu : throw self::badShape($fn);
    }
}
