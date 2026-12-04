package rules

import (
	"reflect"
	"testing"

	"github.com/kenzok8/tower/internal/model"
)

func TestParseSurgeBypassLists(t *testing.T) {
	text := `[General]
skip-proxy = 192.168.0.0/16, 10.0.0.0/8, localhost, *.local, bad host, a=b
tun-excluded-routes = 192.168.0.0/16, fd00::/8, 10.0.0.0/33, example.com

[Proxy Group]
Proxy = select, DIRECT

[Rule]
FINAL,Proxy
`
	scheme, err := Parse(text, nil)
	if err != nil {
		t.Fatalf("Parse: %v", err)
	}
	if scheme.NetworkSettings == nil {
		t.Fatal("NetworkSettings is nil")
	}
	wantHosts := []string{"192.168.0.0/16", "10.0.0.0/8", "localhost", "*.local"}
	if !reflect.DeepEqual(scheme.NetworkSettings.SkipProxyHosts, wantHosts) {
		t.Errorf("skipProxyHosts = %v, want %v", scheme.NetworkSettings.SkipProxyHosts, wantHosts)
	}
	wantRoutes := []string{"192.168.0.0/16", "fd00::/8"}
	if !reflect.DeepEqual(scheme.NetworkSettings.TunExcludedRoutes, wantRoutes) {
		t.Errorf("tunExcludedRoutes = %v, want %v", scheme.NetworkSettings.TunExcludedRoutes, wantRoutes)
	}
	if scheme.NetworkSettings.CarriesDNSSettings() {
		t.Error("bypass lists alone must not carry DNS settings")
	}
	if !scheme.NetworkSettings.CarriesBypassLists() {
		t.Error("CarriesBypassLists must be true")
	}
}

func TestParseSurgeBypassTunDropsDomains(t *testing.T) {
	text := `[General]
bypass-tun = 172.16.0.0/12, localhost

[Proxy Group]
Proxy = select, DIRECT

[Rule]
FINAL,Proxy
`
	scheme, err := Parse(text, nil)
	if err != nil {
		t.Fatalf("Parse: %v", err)
	}
	if scheme.NetworkSettings == nil {
		t.Fatal("NetworkSettings is nil")
	}
	wantRoutes := []string{"172.16.0.0/12"}
	if !reflect.DeepEqual(scheme.NetworkSettings.TunExcludedRoutes, wantRoutes) {
		t.Errorf("tunExcludedRoutes = %v, want %v", scheme.NetworkSettings.TunExcludedRoutes, wantRoutes)
	}
	if len(scheme.NetworkSettings.SkipProxyHosts) != 0 {
		t.Errorf("skipProxyHosts = %v, want empty (the source set none)", scheme.NetworkSettings.SkipProxyHosts)
	}
}

func TestParseINIBypassLists(t *testing.T) {
	text := `skip-proxy=192.168.0.0/16, localhost
tun-excluded-routes=10.0.0.0/8
custom_proxy_group=Proxy` + "`select`DIRECT\n" + `ruleset=Proxy,[]FINAL
`
	scheme, err := parseINI(text, nil)
	if err != nil {
		t.Fatalf("parseINI: %v", err)
	}
	if scheme.NetworkSettings == nil {
		t.Fatal("NetworkSettings is nil")
	}
	wantHosts := []string{"192.168.0.0/16", "localhost"}
	if !reflect.DeepEqual(scheme.NetworkSettings.SkipProxyHosts, wantHosts) {
		t.Errorf("skipProxyHosts = %v, want %v", scheme.NetworkSettings.SkipProxyHosts, wantHosts)
	}
	wantRoutes := []string{"10.0.0.0/8"}
	if !reflect.DeepEqual(scheme.NetworkSettings.TunExcludedRoutes, wantRoutes) {
		t.Errorf("tunExcludedRoutes = %v, want %v", scheme.NetworkSettings.TunExcludedRoutes, wantRoutes)
	}
}

func TestEmptyNetworkSettingsKeepsBypassOnly(t *testing.T) {
	if got := emptyNetworkSettings(&model.RuleSchemeNetworkSettings{SkipProxyHosts: []string{"localhost"}}); got == nil {
		t.Error("bypass-only settings must not be dropped")
	}
	if got := emptyNetworkSettings(&model.RuleSchemeNetworkSettings{}); got != nil {
		t.Error("empty settings must be dropped")
	}
}
