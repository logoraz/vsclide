(defpackage :clide/tests/scheme/tokens
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:scheme-suite)
  (:import-from :clide/tests/harness/unit
                #:typed)
  (:import-from :clide/sexp/dialect
                #:find-dialect)
  (:documentation "The color tokens of Scheme."))

(in-package :clide/tests/scheme/tokens)


;;; Code:

(in-suite scheme-suite)

(defun scheme (text)
  "Return the tokens of TEXT, read as Scheme, as (type . text) pairs."
  (typed text :dialect (find-dialect "scheme")))

(test scheme-tokens-atoms-and-comments
  "Constants, quotes and the kinds of comments."
  (is (equal '(("constantLanguage" . "#t") ("constantLanguage" . "#false")
               ("number" . "1/2") ("quote" . "'")
               ("keywordSymbol" . "#:key") ("character" . "#\\a")
               ("string" . "\"s\""))
             (scheme "#t #false 1/2 'sym #:key #\\a \"s\"")))
  (is (equal '(("comment" . "; a") ("blockComment" . "#| b |#")
               ("comment" . "#;(x y)") ("blockComment" . "#! c !#"))
             (scheme "; a
#| b |# #;(x y) #! c !#"))))

(test scheme-tokens-define
  "A definition names a function, whatever way the header is written."
  (is (equal '(("definer" . "define") ("functionName" . "f")
               ("parameter" . "a") ("lambdaKeyword" . "#:optional")
               ("parameter" . "b") ("number" . "1")
               ("parameter" . "rest") ("parameter" . "a"))
             (scheme "(define (f a #:optional (b 1) . rest) a)")))
  (is (equal '(("definer" . "define") ("functionName" . "f")
               ("parameter" . "a") ("parameter" . "b")
               ("parameter" . "a") ("parameter" . "b"))
             (scheme "(define ((f a) b) a b)")))
  (is (equal '(("definerVariable" . "define") ("variableName" . "x")
               ("number" . "42"))
             (scheme "(define x 42)")))
  (is (equal '(("definer" . "define") ("functionName" . "g")
               ("special" . "lambda") ("parameter" . "y")
               ("parameter" . "y"))
             (scheme "(define g (lambda (y) y))")))
  (is (equal '(("special" . "lambda") ("parameter" . "args")
               ("parameter" . "args"))
             (scheme "(lambda args args)"))))

(test scheme-tokens-binders
  "Named let, let-values, do and case-lambda bind for their bodies."
  (is (equal '(("special" . "let") ("localFunction" . "loop")
               ("localVariable" . "i") ("number" . "0")
               ("localFunction" . "loop") ("localVariable" . "i"))
             (scheme "(let loop ((i 0)) (loop i))")))
  (is (equal '(("special" . "let-values") ("localVariable" . "a")
               ("localVariable" . "b") ("functionCall" . "values")
               ("number" . "1") ("number" . "2") ("localVariable" . "a"))
             (scheme "(let-values (((a b) (values 1 2))) a)")))
  (is (equal '(("special" . "case-lambda") ("parameter" . "a")
               ("parameter" . "a") ("parameter" . "a") ("parameter" . "b")
               ("functionCall" . "list") ("parameter" . "a")
               ("parameter" . "b"))
             (scheme "(case-lambda ((a) a) ((a b) (list a b)))"))))

(test scheme-tokens-records-and-types
  "A record names its type, constructor, predicate and accessors."
  (is (equal '(("definerType" . "define-record-type")
               ("typeName" . "<point>") ("functionName" . "make-point")
               ("functionName" . "point?") ("functionName" . "point-x")
               ("functionName" . "set-point-x!"))
             (scheme "(define-record-type <point> (make-point x y) point?
  (x point-x set-point-x!))")))
  (is (equal '(("definer" . "define-method") ("functionName" . "area")
               ("parameter" . "s") ("typeReference" . "<shape>")
               ("parameter" . "s"))
             (scheme "(define-method (area (s <shape>)) s)"))))

(test scheme-tokens-modules
  "A module name is a package name, in its definition and its uses."
  (is (equal '(("definerType" . "define-module") ("packageName" . "guix")
               ("packageName" . "packages") ("keywordSymbol" . "#:use-module")
               ("packageName" . "ice-9") ("packageName" . "match")
               ("keywordSymbol" . "#:export"))
             (scheme "(define-module (guix packages)
  #:use-module (ice-9 match) #:export (f))")))
  (is (equal '(("special" . "use-modules") ("packageName" . "srfi")
               ("packageName" . "srfi-1") ("packageName" . "ice-9")
               ("packageName" . "match") ("keywordSymbol" . "#:select"))
             (scheme "(use-modules (srfi srfi-1)
  ((ice-9 match) #:select (match)))"))))

(test scheme-tokens-macros-and-match
  "The symbols of a pattern are variables in its template."
  (is (equal '(("definer" . "define-syntax-rule") ("functionName" . "swap!")
               ("localVariable" . "a") ("localVariable" . "b")
               ("special" . "set!") ("localVariable" . "a")
               ("localVariable" . "b"))
             (scheme "(define-syntax-rule (swap! a b) (set! a b))")))
  (is (equal '(("special" . "match") ("localVariable" . "a")
               ("localVariable" . "b") ("functionCall" . "+")
               ("localVariable" . "a") ("localVariable" . "b"))
             (scheme "(match x ((a b) (+ a b)))"))))

(test scheme-tokens-guix
  "A gexp is code, and so is what #$ puts into it."
  (is (equal '(("quote" . "#~") ("special" . "begin")
               ("functionCall" . "mkdir") ("quote" . "#$")
               ("specialVariable" . "%output"))
             (scheme "#~(begin (mkdir #$%output))")))
  (is (equal '(("quote" . "`") ("quote" . ",") ("functionCall" . "f"))
             (scheme "`(a ,(f))"))))

(test scheme-tokens-brackets-and-else
  "Square brackets are lists, and else is no call."
  (is (equal '(("special" . "cond") ("functionCall" . "p?")
               ("number" . "1") ("special" . "else") ("number" . "2"))
             (scheme "(cond [(p? x) 1] [else 2])"))))
