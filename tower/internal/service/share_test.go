package service

import (
	"testing"

	"github.com/kenzok8/tower/internal/generator"
	"github.com/kenzok8/tower/internal/model"
	"github.com/kenzok8/tower/internal/parser"
	"github.com/kenzok8/tower/internal/store"
)

const shareUUID = "11111111-2222-3333-4444-555555555555"

// dae and daede read VMess only as v2rayN JSON, which cannot hold REALITY.
func TestDaeSkipsVMessReality(t *testing.T) {
	plain := parser.ParseURI("vmess://"+shareUUID+"@1.2.3.4:443?security=tls&sni=a.com#plain", "s")
	reality := parser.ParseURI("vmess://"+shareUUID+"@1.2.3.4:443?security=reality&sni=a.com&pbk=key#reality", "s")
	if plain == nil || reality == nil {
		t.Fatal("test links rejected")
	}
	if !reusableShareLink("vmess", generator.Link(*plain)) || reusableShareLink("vmess", generator.Link(*reality)) {
		t.Error("daede share must keep the plain node and skip the REALITY one")
	}
	st := &store.State{Nodes: []model.ProxyNode{*plain, *reality}}
	for _, target := range []model.ClientTarget{model.ClientDAE, model.ClientHonk} {
		if got := daeLinkableNodes(target, st, "s"); len(got) != 1 || got[0].Name != "plain" {
			t.Errorf("%s nodes = %+v", target, got)
		}
	}
}
