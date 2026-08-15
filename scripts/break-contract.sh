#!/usr/bin/env bash
#
# The lesson the whole repo exists for.
#
# Makes a change to the provider that looks completely harmless — renaming a
# JSON field — and shows that:
#
#   * the provider's own unit tests can still pass,
#   * the code compiles,
#   * and Pact fails the build anyway, naming the consumer that would break.
#
#   scripts/break-contract.sh break   apply the change and watch it fail
#   scripts/break-contract.sh fix     put it back

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

cd "$REPO_ROOT"

TARGET="services/product-service/src/main/java/com/example/products/domain/Product.java"
BACKUP_DIR=".demo-backup"
BACKUP="$BACKUP_DIR/Product.java.orig"

action="${1:-break}"

case "$action" in
  break)
    if [[ -f "$BACKUP" ]]; then
      warn "The contract is already broken. Run 'make fix-contract' first."
      exit 1
    fi

    step "Renaming the 'name' field to 'title' in the provider's JSON"
    info "A product manager asked for clearer naming. Seems harmless."

    mkdir -p "$BACKUP_DIR"
    cp "$TARGET" "$BACKUP"

    # A Jackson annotation is enough: the Java field keeps its name, so every
    # line of Java in the service still compiles and every internal test that
    # touches `product.name()` still passes. Only the wire format changes —
    # which is exactly the class of change that slips through code review.
    perl -0pi -e 's{^import java\.time\.Instant;}{import com.fasterxml.jackson.annotation.JsonProperty;\nimport java.time.Instant;}m' "$TARGET"
    perl -0pi -e 's{^        String name,}{        \@JsonProperty("title") String name,}m' "$TARGET"

    if ! grep -q 'JsonProperty("title")' "$TARGET"; then
      cp "$BACKUP" "$TARGET"; rm -rf "$BACKUP_DIR"
      fail "Could not apply the change — $TARGET does not look as expected."
    fi
    ok "Applied. The provider now serialises {\"title\": ...} instead of {\"name\": ...}"

    step "The provider's own test suite still passes"
    info "Nothing here knows that anyone depends on the field being called 'name'."
    if (cd services/product-service && ./gradlew --no-daemon --console=plain test -q); then
      ok "./gradlew test — GREEN. Ship it?"
    else
      warn "Provider tests failed (unexpected, but it does not change the lesson)."
    fi

    step "Now ask the contract"
    set +e
    (cd services/product-service && ./gradlew --no-daemon --console=plain pactVerifyLocal)
    verify_status=$?
    set -e

    printf '\n'
    if [[ $verify_status -ne 0 ]]; then
      ok "Pact FAILED the build — exactly as it should."
      info "Read the failure above: it names the consumer (orders-web), the"
      info "interaction, and the precise field that went missing."
    else
      fail "Pact did not catch the change. That should not happen — please open an issue."
    fi

    printf '\n'
    info "Next:"
    info "  make fix-contract                 put the field back"
    info "  make provider-verify              publish the FAILING result to the broker,"
    info "                                    then 'make can-i-deploy-consumer' is refused"
    ;;

  fix)
    [[ -f "$BACKUP" ]] || fail "Nothing to restore — the contract is not broken."

    step "Restoring $TARGET"
    cp "$BACKUP" "$TARGET"
    rm -rf "$BACKUP_DIR"
    ok "Reverted."

    step "Re-verifying"
    (cd services/product-service && ./gradlew --no-daemon --console=plain pactVerifyLocal)
    ok "Contract satisfied again."
    ;;

  *)
    fail "Usage: $0 [break|fix]"
    ;;
esac
