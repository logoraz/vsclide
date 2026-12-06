# Syntax highlighting

VSCLIDE colors Common Lisp in three layers. Each refines the one
before; none needs you to change your theme.

| Layer      | Source                                    | Needs a Lisp |
| ---------- | ----------------------------------------- | ------------ |
| Grammar    | A TextMate grammar, always on             | No           |
| Reader     | clide's Eclector reader reads your code   | No           |
| Image      | The slynk connection, once connected      | Yes          |

The reader knows definitions, parameters and where they are used, calls,
reader macros and `#+` and `#-`. The image adds what only a running Lisp
knows: macros it has loaded, the features that decide `#+` and `#-`, and
the types you and your libraries define.

## Colors

These are the colors VSCLIDE sets, for a dark theme.

| Color      | Hex       | Marks                                     |
| ---------- | --------- | ----------------------------------------- |
| Purple     | `#e0a8e8` | Definers, special operators, macros       |
| Gray-blue  | `#80a8c8` | The name being defined                    |
| Gold       | `#f8d078` | A package named by a keyword              |
| Teal       | `#4ec9b0` | A reference to a type                     |
| Light blue | `#b8d0f8` | Keywords, features, package prefixes      |
| Pale blue  | `#b0c8f0` | Uninterned symbols                        |
| Orange     | `#e8b068` | Numbers, characters, `&optional` and such |
| Olive      | `#b0c870` | Strings                                   |
| Gray       | `#707070` | Comments, forms `#+` and `#-` remove      |
| Light gray | `#b0b0b0` | Quotes and reader macro prefixes          |

VSCLIDE sets no color for calls, parameters, local variables and
functions, `*special*` variables, `+constants+`, `t` and `nil`. Your
VS Code color theme colors those, so they differ from theme to theme.

## Token types

The reader names each part of your code by one of these types. Those
marked "Not set" have no color of VSCLIDE's, so your theme colors them;
you can give one a color by its name in
`editor.semanticTokenColorCustomizations`, as `functionCall`.

| Token type           | Marks                                    | Color      |
| -------------------- | ---------------------------------------- | ---------- |
| `comment`            | A `;` comment                            | Gray       |
| `blockComment`       | A block comment                          | Gray       |
| `string`             | A string                                 | Olive      |
| `escape`             | An escape in a string                    | Orange     |
| `character`          | A character literal                      | Orange     |
| `number`             | A number                                 | Orange     |
| `quote`              | A quote, backquote or comma              | Light gray |
| `functionQuote`      | The `#'` before a function name          | Light gray |
| `readerMacro`        | A reader macro prefix                    | Light gray |
| `featureTest`        | `#+` or `#-`                             | Purple     |
| `featureOperator`    | `and`, `or` or `not` in a feature test   | Purple     |
| `featureName`        | A feature name                           | Light blue |
| `suppressed`         | A form `#+` or `#-` removes              | Gray       |
| `special`            | A special operator or standard macro     | Purple     |
| `macro`              | A macro the Lisp has loaded              | Purple     |
| `definer`            | The head of a function definition        | Purple     |
| `definerVariable`    | The head of a variable definition        | Purple     |
| `definerType`        | The head of a type or package definition | Purple     |
| `functionName`       | The name of a function being defined     | Gray-blue  |
| `variableName`       | The name of a variable being defined     | Gray-blue  |
| `typeName`           | The name of a type being defined         | Gray-blue  |
| `packageName`        | The name of a package being defined      | Gray-blue  |
| `packageNameKeyword` | The same, written as a keyword           | Gold       |
| `lambdaKeyword`      | A lambda list keyword                    | Orange     |
| `keywordSymbol`      | A keyword                                | Light blue |
| `namespace`          | A package prefix                         | Light blue |
| `constantLanguage`   | `t` or `nil`                             | Not set    |
| `constantOther`      | A `+constant+`                           | Not set    |
| `specialVariable`    | A `*special*` variable                   | Not set    |
| `uninterned`         | An uninterned symbol                     | Pale blue  |
| `barSymbol`          | A symbol written between bars            | Not set    |
| `parameter`          | A parameter in a lambda list             | Not set    |
| `localVariable`      | A variable bound by `let` and the like   | Not set    |
| `localFunction`      | A function bound by `flet` or `labels`   | Not set    |
| `functionCall`       | The head of a call                       | Not set    |
| `typeReference`      | A reference to a type                    | Teal       |

## Types

A name after `defclass`, `defstruct` or `define-condition` is a
definition, so it is gray-blue. Every use of a type is a reference, so it
is green, wherever the type is defined. The reader treats these as type
positions: superclass lists, method specializers, and `:include`.

- **Without a Lisp:** the types the standard defines are green at once.
  Your own types stay plain, because the reader cannot know them.
- **With a Lisp:** every name in a type position that the image knows as
  a class, a structure or a `deftype` turns green, yours and your
  libraries'.
- **After you define one:** evaluating, compiling or loading the form, or
  a REPL result, recolors the open files, so a new type turns green
  without an edit.

## Macros

Without a Lisp, the reader colors the standard macros and special
operators like `let` and `if`. Once connected, the macros your image has
loaded are colored the same way. The `vsclide.highlighting.loadedMacros`
setting turns this off.

## Settings

| Setting                                | What it does                                            |
| -------------------------------------- | ------------------------------------------------------- |
| `vsclide.highlighting.reader`          | Color with clide's reader; the grammar alone when off.  |
| `vsclide.highlighting.loadedMacros`    | Color calls to macros loaded in the image as macros.    |
| `vsclide.highlighting.suppressedForms` | Draw forms `#+` and `#-` remove as comments.            |

## Changing a color

VSCLIDE sets these in `editor.tokenColorCustomizations` for the
`commonlisp` scopes, so you can override any of them in your own
settings. For example, to make type references orange:

```json
"editor.tokenColorCustomizations": {
  "[*]": {
    "textMateRules": [
      {
        "scope": "support.class.commonlisp",
        "settings": { "foreground": "#e8b068" }
      }
    ]
  }
}
```

Tokens with no color of VSCLIDE's follow the scopes of your theme, so
the theme sets the colors of calls, parameters and local names.
