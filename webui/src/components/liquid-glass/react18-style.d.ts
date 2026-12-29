// The liquid-glass kit targets React 19, where <style href precedence> is hoisted and
// deduplicated by the renderer. This WebUI runs React 18, whose types do not know those
// two style attributes yet; the elements still render and the CSS still applies.
import "react";

declare module "react" {
  interface StyleHTMLAttributes<T> extends HTMLAttributes<T> {
    href?: string;
    precedence?: string;
  }
}
