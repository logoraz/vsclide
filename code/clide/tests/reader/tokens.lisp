(defpackage :clide/tests/reader/tokens
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:reader-suite)
  (:import-from :clide/reader/tokens
                #:tokenize
                #:token-start
                #:token-end
                #:token-type)
  (:import-from :clide/tests/harness/unit
                #:typed)
  (:documentation "Tokens: what the reader makes of Lisp text."))

(in-package :clide/tests/reader/tokens)


;;; Code:

(in-suite reader-suite)

(test tokens-definition
  "A definition has its head, its name and its parameters told apart."
  (is (equal '(("definer" . "defun") ("functionName" . "greet")
               ("parameter" . "name") ("lambdaKeyword" . "&optional")
               ("parameter" . "title") ("parameter" . "name"))
             (typed "(defun greet (name &optional title) name)")))
  (is (equal '(("definerVariable" . "defvar")
               ("variableName" . "*counter*")
               ("specialVariable" . "*counter*"))
             (typed "(defvar *counter* *counter*)"))))

(test tokens-package-name
  "A package named by a keyword is told from one named otherwise."
  (is (equal '(("definerType" . "defpackage")
               ("packageNameKeyword" . ":locutus"))
             (typed "(defpackage :locutus)")))
  (is (equal '(("definerType" . "defpackage")
               ("packageName" . "#:locutus"))
             (typed "(defpackage #:locutus)")))
  (is (equal '(("definerType" . "defpackage")
               ("packageName" . "locutus"))
             (typed "(defpackage locutus)"))))

(test tokens-scope
  "A parameter or local is told wherever it is used, and not outside."
  (is (equal '(("special" . "let") ("localVariable" . "n")
               ("functionCall" . "f") ("localVariable" . "n"))
             (typed "(let ((n x)) (f n))")))
  (is (equal '(("special" . "let") ("localVariable" . "n")
               ("functionCall" . "f"))
             (typed "(let ((n x)) y) (f n)"))))

(test tokens-quoted-data-is-no-call
  "A quoted list is data, and a comma goes back to code."
  (is (equal '(("quote" . "'") ("keywordSymbol" . ":a"))
             (typed "'(foo :a)")))
  (is (equal '(("quote" . "`") ("quote" . ",") ("functionCall" . "g"))
             (typed "`(foo ,(g))"))))

(test tokens-comments-and-features
  "Comments and the branches a feature removes are told apart."
  (is (equal '(("comment" . "; hi") ("blockComment" . "#| x |#"))
             (typed (format nil "; hi~%#| x |#"))))
  (is (equal '(("featureTest" . "#+") ("featureName" . "sbcl")
               ("functionCall" . "a") ("suppressed" . "#-sbcl (b)"))
             (typed "#+sbcl (a) #-sbcl (b)" :features '(:sbcl)))))

(test tokens-string-escapes
  "An escape in a string is apart from the string around it."
  (is (equal '(("string" . "\"a") ("escape" . "\\n") ("string" . "b\""))
             (typed "\"a\\nb\""))))

(test tokens-package-prefix
  "A package prefix is a namespace, and the rest is what it names."
  (is (equal '(("namespace" . "cl") ("special" . "when"))
             (typed "(cl:when x)")))
  (is (equal '(("namespace" . "cl") ("definer" . "defun")
               ("functionName" . "f"))
             (typed "(cl:defun f ())" :features '()))))

(test tokens-count-utf16-units
  "Offsets count UTF-16 code units, two for a character above #xFFFF."
  (let* ((text (format nil "(f \"~c\" 1)" (code-char #x1F600)))
         (tokens (tokenize text))
         (number (find "number" tokens :key #'token-type :test #'string=)))
    (is (= 8 (token-start number)))
    (is (= 9 (token-end number)))))

(test tokens-never-overlap
  "The tokens of any text are in order and apart, whatever the text."
  (dolist (text '("(" "(defun" "#+" "'" "`(,@" "\"\\" "(let ((a" "#|"
                  "(loop for x in y collect (f x))" "#'(lambda (x) x)"))
    (let ((end 0))
      (dolist (token (tokenize text))
        (is (<= end (token-start token) (token-end token)))
        (setf end (token-end token))))))

(test tokens-local-functions
  "flet and labels name local functions, in scope where the form says."
  (is (equal '(("special" . "flet") ("localFunction" . "h")
               ("parameter" . "x") ("parameter" . "x")
               ("localFunction" . "h"))
             (typed "(flet ((h (x) x)) (h y))")))
  (is (equal '(("special" . "flet") ("localFunction" . "h")
               ("functionCall" . "h") ("localFunction" . "h"))
             (typed "(flet ((h () (h))) (h))")))
  (is (equal '(("special" . "labels") ("localFunction" . "h")
               ("localFunction" . "h") ("localFunction" . "h"))
             (typed "(labels ((h () (h))) (h))"))))

(test tokens-loop-variables
  "The variables of loop are bound, its words special."
  (is (equal '(("special" . "loop") ("special" . "for")
               ("localVariable" . "x") ("special" . "in")
               ("special" . "collect") ("functionCall" . "f")
               ("localVariable" . "x"))
             (typed "(loop for x in xs collect (f x))")))
  (is (equal '(("special" . "loop") ("special" . "for")
               ("localVariable" . "a") ("localVariable" . "b")
               ("special" . "=") ("special" . "collect")
               ("localVariable" . "a"))
             (typed "(loop for (a . b) = l collect a)"))))

(test tokens-class-code
  "The code of a class is told apart from its data."
  (is (equal '(("definerType" . "define-condition") ("typeName" . "e")
               ("typeReference" . "error") ("keywordSymbol" . ":initarg")
               ("keywordSymbol" . ":code")
               ("keywordSymbol" . ":initform") ("functionCall" . "d")
               ("keywordSymbol" . ":type")
               ("keywordSymbol" . ":report") ("special" . "lambda")
               ("parameter" . "c") ("functionCall" . "f")
               ("parameter" . "c") ("keywordSymbol" . ":documentation")
               ("string" . "\"x\""))
             (typed (format nil "(define-condition e (error)~%~
                                   ((code :initarg :code :initform (d))~%~
                                    (data :type (or a b)))~%~
                                   (:report (lambda (c) (f c)))~%~
                                   (:documentation \"x\"))"))))
  (is (equal '(("definerType" . "defclass") ("typeName" . "c")
               ("typeCandidate" . "a") ("typeCandidate" . "b")
               ("keywordSymbol" . ":initform") ("functionCall" . "f")
               ("number" . "1") ("keywordSymbol" . ":default-initargs")
               ("keywordSymbol" . ":k") ("functionCall" . "g")
               ("keywordSymbol" . ":j") ("number" . "2"))
             (typed (format nil "(defclass c (a b) ((x :initform (f 1)))~%~
                                   (:default-initargs :k (g) :j 2))"))))
  (is (equal '(("definerType" . "defstruct") ("typeName" . "s")
               ("keywordSymbol" . ":constructor") ("parameter" . "a")
               ("lambdaKeyword" . "&optional") ("parameter" . "z")
               ("functionCall" . "h") ("string" . "\"d\"")
               ("functionCall" . "f") ("keywordSymbol" . ":type")
               ("functionCall" . "g"))
             (typed "(defstruct (s (:constructor mk (a &optional (z (h)))))
                       \"d\" a (b (f) :type integer) (c (g)))")))
  (is (equal '(("definerType" . "defstruct") ("typeName" . "s")
               ("keywordSymbol" . ":include") ("typeCandidate" . "p")
               ("functionCall" . "f"))
             (typed "(defstruct (s (:include p (x (f))))))"))))

(test tokens-method-specializers
  "A specializer of a method is a type, and what it takes is code."
  (is (equal '(("definer" . "defmethod") ("functionName" . "m")
               ("keywordSymbol" . ":around") ("parameter" . "x")
               ("typeCandidate" . "foo") ("parameter" . "y")
               ("typeReference" . "eql") ("number" . "1")
               ("parameter" . "w") ("constantLanguage" . "t")
               ("lambdaKeyword" . "&optional") ("parameter" . "z")
               ("number" . "2") ("parameter" . "z-p")
               ("functionCall" . "f") ("parameter" . "x"))
             (typed "(defmethod m :around ((x foo) (y (eql 1)) (w t)
                                     &optional (z 2 z-p))
                       (f x))")))
  (is (equal '(("definer" . "defun") ("functionName" . "m")
               ("parameter" . "x") ("parameter" . "foo"))
             (typed "(defun m ((x foo)))"))))

(test tokens-type-references
  "The standard's types are references; the reader cannot know others."
  (is (equal '(("definerType" . "defclass") ("typeName" . "a")
               ("definerType" . "defclass") ("typeName" . "c")
               ("typeCandidate" . "a") ("typeReference" . "hash-table")
               ("typeCandidate" . "zz"))
             (typed "(defclass a () ()) (defclass c (a hash-table zz) ())")))
  (is (equal '(("definerType" . "defstruct") ("typeName" . "s")
               ("definer" . "defmethod") ("functionName" . "m")
               ("parameter" . "x") ("typeCandidate" . "s")
               ("parameter" . "y") ("typeReference" . "integer")
               ("parameter" . "z") ("typeReference" . "member")
               ("number" . "1") ("parameter" . "x"))
             (typed "(defstruct s a)
                     (defmethod m ((x s) (y integer) (z (member 1))) x)"))))

(test tokens-other-binders
  "do, handler-case, with-slots and with-gensyms bind for their bodies."
  (is (equal '(("special" . "do") ("localVariable" . "i")
               ("localVariable" . "i"))
             (typed "(do ((i x)) (y) i)")))
  (is (equal '(("special" . "handler-case") ("functionCall" . "f")
               ("parameter" . "e") ("functionCall" . "g")
               ("parameter" . "e"))
             (typed "(handler-case (f) (error (e) (g e)))")))
  (is (equal '(("special" . "with-slots") ("localVariable" . "a")
               ("localVariable" . "a"))
             (typed "(with-slots (a) o a)")))
  (is (equal '(("special" . "with-gensyms") ("localVariable" . "g")
               ("localVariable" . "g"))
             (typed "(with-gensyms (g) g)"))))
