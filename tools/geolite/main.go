// Command geolite builds stripped-down geoip.dat / geosite.dat files for Xray-core.
//
// Xray-core v25+ (common/geodata) reads geodata files as protobuf lists:
//
//	GeoIPList  { repeated GeoIP  entry = 1; }   GeoIP  { string code = 1; repeated CIDR cidr = 2; ... }
//	GeoSiteList{ repeated GeoSite entry = 1; }  GeoSite{ string code = 1; repeated Domain domain = 2; }
//
// The official v2fly files contain ~250 IP categories and ~1500 site categories.
// On iOS the PacketTunnel extension has a ~50 MB memory budget, and Xray-core keeps
// the raw .dat files around while it builds matchers. Keeping only the categories
// that our subscriptions actually use (ru / private and category-ru / private)
// shrinks both files from tens of megabytes to roughly a hundred kilobytes.
//
// The filter works directly on the protobuf wire format: every top-level entry is
// inspected for its field 1 (code) and either copied verbatim or dropped. Entries
// that are kept are byte-for-byte identical to the upstream ones, so Xray-core
// parses them exactly as it parses the full files.
package main

import (
	"errors"
	"flag"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"google.golang.org/protobuf/encoding/protowire"
)

const (
	defaultGeoIPURL   = "https://github.com/v2fly/geoip/releases/latest/download/geoip.dat"
	defaultGeoSiteURL = "https://github.com/v2fly/domain-list-community/releases/latest/download/dlc.dat"
	maxDownloadBytes  = 256 << 20
)

// stringList is a comma separated flag value.
type stringList struct {
	values []string
}

func (s *stringList) String() string {
	return strings.Join(s.values, ",")
}

func (s *stringList) Set(raw string) error {
	s.values = nil
	for _, part := range strings.Split(raw, ",") {
		part = strings.ToLower(strings.TrimSpace(part))
		if part == "" {
			continue
		}
		s.values = append(s.values, part)
	}
	return nil
}

func (s *stringList) set() map[string]struct{} {
	out := make(map[string]struct{}, len(s.values))
	for _, v := range s.values {
		out[v] = struct{}{}
	}
	return out
}

func main() {
	var (
		outDir        = flag.String("out", "Resources/Geo", "directory to write geoip.dat and geosite.dat into")
		cacheDir      = flag.String("cache", ".geocache", "directory used to cache downloaded upstream files")
		geoipURL      = flag.String("geoip-url", defaultGeoIPURL, "source geoip.dat URL")
		geositeURL    = flag.String("geosite-url", defaultGeoSiteURL, "source geosite.dat (dlc.dat) URL")
		geoipCodes    = stringList{values: []string{"ru", "private"}}
		geositeCodes  = stringList{values: []string{"ru", "category-ru", "private"}}
		geoipRequired = stringList{values: []string{"ru", "private"}}
		siteRequired  = stringList{values: []string{"ru", "category-ru", "private"}}
	)
	flag.Var(&geoipCodes, "geoip-codes", "comma separated geoip codes to keep (case-insensitive)")
	flag.Var(&geositeCodes, "geosite-codes", "comma separated geosite codes to keep (case-insensitive)")
	flag.Var(&geoipRequired, "geoip-required", "comma separated geoip codes that must exist in the source file")
	flag.Var(&siteRequired, "geosite-required", "comma separated geosite codes that must exist in the source file")
	flag.Parse()

	if err := run(*outDir, *cacheDir, *geoipURL, *geositeURL, geoipCodes, geositeCodes, geoipRequired, siteRequired); err != nil {
		fmt.Fprintln(os.Stderr, "geolite:", err)
		os.Exit(1)
	}
}

func run(outDir, cacheDir, geoipURL, geositeURL string, geoipCodes, geositeCodes, geoipRequired, siteRequired stringList) error {
	if err := os.MkdirAll(outDir, 0o755); err != nil {
		return err
	}
	if err := os.MkdirAll(cacheDir, 0o755); err != nil {
		return err
	}

	geoipSource, err := loadOrDownload(geoipURL, filepath.Join(cacheDir, "geoip.dat"))
	if err != nil {
		return fmt.Errorf("load geoip source: %w", err)
	}
	geositeSource, err := loadOrDownload(geositeURL, filepath.Join(cacheDir, "dlc.dat"))
	if err != nil {
		return fmt.Errorf("load geosite source: %w", err)
	}

	if err := buildFile(filepath.Join(outDir, "geoip.dat"), geoipSource, geoipCodes, geoipRequired, nil); err != nil {
		return fmt.Errorf("geoip: %w", err)
	}
	// v2fly's domain-list-community no longer ships a plain "ru" category: the
	// Russia list lives in "category-ru". Many Xray configs still say
	// geosite:ru, so we add "RU" as an alias of "CATEGORY-RU" when it is missing.
	// That keeps geosite:ru, geosite:category-ru and geosite:private all working.
	siteAliases := map[string]string{"ru": "category-ru"}
	if err := buildFile(filepath.Join(outDir, "geosite.dat"), geositeSource, geositeCodes, siteRequired, siteAliases); err != nil {
		return fmt.Errorf("geosite: %w", err)
	}
	return nil
}

func loadOrDownload(url, cachePath string) ([]byte, error) {
	if info, err := os.Stat(cachePath); err == nil && info.Size() > 0 {
		return os.ReadFile(cachePath)
	} else if err != nil && !errors.Is(err, os.ErrNotExist) {
		return nil, err
	}

	client := &http.Client{Timeout: 5 * time.Minute}
	resp, err := client.Get(url)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("GET %s: %s", url, resp.Status)
	}

	tmp, err := os.CreateTemp(filepath.Dir(cachePath), ".download-*.tmp")
	if err != nil {
		return nil, err
	}
	published := false
	defer func() {
		if !published {
			_ = os.Remove(tmp.Name())
		}
	}()

	limited := io.LimitReader(resp.Body, maxDownloadBytes+1)
	n, copyErr := io.Copy(tmp, limited)
	if copyErr != nil {
		_ = tmp.Close()
		return nil, copyErr
	}
	if n == 0 {
		_ = tmp.Close()
		return nil, fmt.Errorf("GET %s: empty response", url)
	}
	if n > maxDownloadBytes {
		_ = tmp.Close()
		return nil, fmt.Errorf("GET %s: response larger than %d bytes", url, maxDownloadBytes)
	}
	if err := tmp.Close(); err != nil {
		return nil, err
	}
	if err := os.Rename(tmp.Name(), cachePath); err != nil {
		return nil, err
	}
	published = true
	return os.ReadFile(cachePath)
}

func buildFile(dest string, source []byte, codes, required stringList, aliases map[string]string) error {
	wanted := codes.set()
	for target := range aliases {
		wanted[target] = struct{}{}
	}
	filtered, found, total, err := filterGeoList(source, wanted, aliases)
	if err != nil {
		return err
	}

	var missingRequired []string
	for _, code := range required.values {
		if found[code] == 0 {
			missingRequired = append(missingRequired, code)
		}
	}
	if len(missingRequired) > 0 {
		return fmt.Errorf("required codes not present in source file: %s", strings.Join(missingRequired, ", "))
	}

	var missingOptional []string
	for _, code := range codes.values {
		if found[code] == 0 {
			missingOptional = append(missingOptional, code)
		}
	}

	tmp := dest + ".tmp"
	if err := os.WriteFile(tmp, filtered, 0o644); err != nil {
		return err
	}
	if err := os.Rename(tmp, dest); err != nil {
		return err
	}

	kept := make([]string, 0, len(found))
	for code := range found {
		kept = append(kept, code)
	}
	sort.Strings(kept)

	fmt.Printf("%-12s %8d source entries -> %d kept (%s); %d bytes -> %d bytes\n",
		filepath.Base(dest), total, len(kept), strings.Join(kept, ", "), len(source), len(filtered))
	if len(missingOptional) > 0 {
		fmt.Printf("%-12s optional codes not present upstream: %s\n", filepath.Base(dest), strings.Join(missingOptional, ", "))
	}
	return nil
}

// filterGeoList copies top-level protobuf entries whose first field (the code)
// matches one of the wanted codes. Unknown top-level fields are preserved.
// Aliases (target -> source) add a copy of the source entry under the target
// code when the source file has no entry with the target code.
func filterGeoList(data []byte, wanted map[string]struct{}, aliases map[string]string) (out []byte, found map[string]int, total int, err error) {
	found = make(map[string]int)
	out = make([]byte, 0, 64*1024)

	// Remember the raw bytes of entries that may be used as alias sources.
	aliasSources := make(map[string]struct{}, len(aliases))
	for _, source := range aliases {
		aliasSources[strings.ToLower(source)] = struct{}{}
	}
	sourceEntries := make(map[string][]byte)

	for len(data) > 0 {
		num, typ, n := protowire.ConsumeTag(data)
		if n < 0 {
			return nil, nil, 0, fmt.Errorf("invalid protobuf tag: %w", protowire.ParseError(n))
		}
		rest := data[n:]

		if num != 1 || typ != protowire.BytesType {
			m := protowire.ConsumeFieldValue(num, typ, rest)
			if m < 0 {
				return nil, nil, 0, fmt.Errorf("invalid field %d: %w", num, protowire.ParseError(m))
			}
			out = append(out, data[:n+m]...)
			data = rest[m:]
			continue
		}

		entry, m := protowire.ConsumeBytes(rest)
		if m < 0 {
			return nil, nil, 0, fmt.Errorf("invalid entry at offset: %w", protowire.ParseError(m))
		}
		total++

		code, err := entryCode(entry)
		if err != nil {
			return nil, nil, 0, err
		}
		lowerCode := strings.ToLower(code)
		if _, ok := aliasSources[lowerCode]; ok {
			sourceEntries[lowerCode] = entry
		}
		if _, ok := wanted[lowerCode]; ok {
			out = append(out, data[:n+m]...)
			found[lowerCode]++
		}
		data = rest[m:]
	}

	for target, source := range aliases {
		target = strings.ToLower(target)
		source = strings.ToLower(source)
		if found[target] > 0 || found[source] == 0 {
			continue
		}
		entry, ok := sourceEntries[source]
		if !ok {
			continue
		}
		rewritten, err := rewriteEntryCode(entry, strings.ToUpper(target))
		if err != nil {
			return nil, nil, 0, fmt.Errorf("alias %s=%s: %w", target, source, err)
		}
		out = protowire.AppendTag(out, 1, protowire.BytesType)
		out = protowire.AppendBytes(out, rewritten)
		found[target]++
	}
	return out, found, total, nil
}

// rewriteEntryCode replaces field 1 (the code) of a serialized GeoIP/GeoSite
// entry and preserves every other field byte-for-byte.
func rewriteEntryCode(entry []byte, code string) ([]byte, error) {
	out := protowire.AppendTag(nil, 1, protowire.BytesType)
	out = protowire.AppendString(out, code)

	rest := entry
	for len(rest) > 0 {
		num, typ, n := protowire.ConsumeTag(rest)
		if n < 0 {
			return nil, fmt.Errorf("invalid tag: %w", protowire.ParseError(n))
		}
		m := protowire.ConsumeFieldValue(num, typ, rest[n:])
		if m < 0 {
			return nil, fmt.Errorf("invalid field %d: %w", num, protowire.ParseError(m))
		}
		if !(num == 1 && typ == protowire.BytesType) {
			out = append(out, rest[:n+m]...)
		}
		rest = rest[n+m:]
	}
	return out, nil
}

// entryCode returns the string value of field 1 of a GeoIP/GeoSite message.
// Both "code" (Xray-core) and "country_code" (v2fly) use field number 1.
func entryCode(entry []byte) (string, error) {
	for len(entry) > 0 {
		num, typ, n := protowire.ConsumeTag(entry)
		if n < 0 {
			return "", fmt.Errorf("invalid entry tag: %w", protowire.ParseError(n))
		}
		rest := entry[n:]
		if num == 1 && typ == protowire.BytesType {
			value, m := protowire.ConsumeBytes(rest)
			if m < 0 {
				return "", fmt.Errorf("invalid code field: %w", protowire.ParseError(m))
			}
			return string(value), nil
		}
		m := protowire.ConsumeFieldValue(num, typ, rest)
		if m < 0 {
			return "", fmt.Errorf("invalid entry field %d: %w", num, protowire.ParseError(m))
		}
		entry = rest[m:]
	}
	return "", nil
}
