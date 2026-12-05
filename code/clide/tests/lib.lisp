(defpackage :clide/tests/lib
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:suite)
  (:import-from :flexi-streams
                #:make-in-memory-input-stream
                #:with-output-to-sequence
                #:string-to-octets)
  (:import-from :com.inuoe.jzon
                #:stringify)
  (:import-from :clide/lib/jsonrpc
                #:read-message
                #:write-message
                #:make-object
                #:make-response
                #:make-error-response
                #:message-id
                #:message-method
                #:message-params
                #:jsonrpc-error
                #:jsonrpc-error-code
                #:make-notification
                #:+parse-error+)
  (:import-from :clide/lib/parent
                #:wait-for-parent-exit)
  (:import-from :clide/lib/reader
                #:scan
                #:node-kind
                #:node-start
                #:node-end
                #:node-children
                #:node-detail
                #:problem-kind)
  (:import-from :clide/lib/tokens
                #:tokenize
                #:token-start
                #:token-end
                #:token-type)
  (:import-from :clide/lib/extension
                #:config-path
                #:config-directory)
  (:import-from :clide/lib/hooks
                #:connect-event
                #:save-event
                #:hook-description
                #:hook-function
                #:hook-name
                #:find-hook
                #:hooks-for)
  (:import-from :clide/lib/vscode
                #:*requester*
                #:vscode-error
                #:vscode-timeout
                #:show-message
                #:ask-input
                #:ask-choice
                #:ask-confirm
                #:editor-file
                #:editor-selection
                #:editor-text
                #:insert-text
                #:replace-selection
                #:replace-text)
  (:import-from :clide/lib/indentation
                #:find-indentation
                #:list-indentations
                #:register-indentation)
  (:import-from :clide/lib/commands
                #:command-description
                #:find-command
                #:list-commands
                #:run-command)
  (:import-from :clide/lib/forms
                #:find-form
                #:define-forms
                #:form-role
                #:form-kind
                #:form-shape
                #:form-code-keys
                #:form-lambda-keys
                #:form-slot-keys)
  (:import-from :clide/lib/slynk-wire
                #:wire-error
                #:sym
                #:foreign-symbol-p
                #:foreign-symbol-name
                #:read-wire-string
                #:write-wire-string
                #:read-packet
                #:write-packet
                #:read-wire-message
                #:write-wire-message)
  (:export #:lib-suite)
  (:documentation "Tests for the lib module."))

(in-package :clide/tests/lib)


;;; Code:

(def-suite lib-suite
  :description "Tests for lib module."
  :in suite)

(in-suite lib-suite)

(defun frame (string)
  "Return STRING framed with a correct Content-Length header, as an
octet vector."
  (let* ((body (string-to-octets string :external-format :utf-8))
         (header (format nil "Content-Length: ~d~c~c~c~c" (length body)
                         #\Return #\Newline #\Return #\Newline)))
    (concatenate '(vector (unsigned-byte 8))
                 (string-to-octets header :external-format :latin-1)
                 body)))

(defun octets-stream (octets)
  "Return a binary input stream that reads OCTETS."
  (make-in-memory-input-stream octets))

(defun written-octets (message)
  "Return the octets WRITE-MESSAGE produces for MESSAGE."
  (with-output-to-sequence (out)
    (write-message out message)))

(defun parse-error-code-p (octets)
  "Return true when reading OCTETS signals a +PARSE-ERROR+."
  (handler-case (progn (read-message (octets-stream octets)) nil)
    (jsonrpc-error (condition)
      (= (jsonrpc-error-code condition) +parse-error+))))

(test frame-round-trip
  "A message written then read back is unchanged."
  (let* ((request (make-object "jsonrpc" "2.0" "id" 7 "method" "ping"
                               "params" (make-object "a" 1)))
         (copy (read-message (octets-stream (written-octets request)))))
    (is (= 7 (message-id copy)))
    (is (string= "ping" (message-method copy)))
    (is (= 1 (gethash "a" (message-params copy))))))

(test frame-multibyte
  "Content-Length counts bytes, so multibyte UTF-8 survives."
  (let* ((text (format nil "h~c~c~c" (code-char 233) (code-char 955)
                       (code-char 26085)))
         (message (make-response 1 text))
         (octets (written-octets message))
         (body-length (length (string-to-octets (stringify message)
                                                :external-format :utf-8)))
         (header (format nil "Content-Length: ~d" body-length)))
    (is (search (string-to-octets header :external-format :latin-1) octets))
    (is (string= text (gethash "result"
                               (read-message (octets-stream octets)))))))

(test frame-crlf-default
  "A message frames the same where flexi-streams defaults to CRLF, as
on Windows: the header ends in one CR LF CR LF and nothing doubles."
  (let* ((flexi-streams:*default-eol-style* :crlf)
         (text (format nil "a~%b"))
         (octets (written-octets (make-response 1 text))))
    (is (null (search #(13 13) octets)))
    (is (search #(13 10 13 10) octets))
    (is (string= text (gethash "result"
                               (read-message (octets-stream octets)))))))

(test read-eof
  "An empty stream returns :EOF."
  (is (eq :eof (read-message (octets-stream #())))))

(test read-bad-header
  "A missing Content-Length signals a parse error."
  (is (parse-error-code-p
       (string-to-octets (format nil "Foo: 1~c~c~c~c{}" #\Return #\Newline
                                 #\Return #\Newline)
                         :external-format :latin-1))))

(test read-bad-json
  "Invalid JSON in a valid frame signals a parse error."
  (is (parse-error-code-p (frame "{not json"))))

(test read-truncated-body
  "A body shorter than Content-Length signals a parse error."
  (let ((octets (frame "{\"id\":1}")))
    (is (parse-error-code-p (subseq octets 0 (- (length octets) 2))))))

(test error-response-shape
  "An error response carries code, message and a null id when absent."
  (let ((response (make-error-response nil -32601 "nope")))
    (is (eq 'null (gethash "id" response)))
    (is (= -32601 (gethash "code" (gethash "error" response))))))

(test notification-shape
  "A notification has a method and params but no id."
  (let ((message (make-notification "ide/output" (make-object "text" "x"))))
    (is (string= "ide/output" (message-method message)))
    (is (null (message-id message)))
    (is (string= "x" (gethash "text" (message-params message))))))


;;; Slynk wire protocol

(defun wire-octets (text)
  "Return the octets of TEXT, UTF-8 encoded."
  (string-to-octets text :external-format :utf-8))

(defun packet-octets (header text)
  "Return HEADER, a string, followed by TEXT as UTF-8, as octets."
  (concatenate '(vector (unsigned-byte 8))
               (string-to-octets header :external-format :latin-1)
               (wire-octets text)))

(defun wire-error-p (thunk)
  "Return true when calling THUNK signals a WIRE-ERROR."
  (handler-case (progn (funcall thunk) nil)
    (wire-error () t)))

(test wire-read-reply
  "A return message reads as nested lists, keywords and numbers."
  (is (equal '(:return (:ok ("a" 1 -2 nil t)) 7)
             (read-wire-string "(:return (:ok (\"a\" 1 -2 nil t)) 7)"))))

(test wire-read-case
  "Keyword names are upcased and NIL and T are accepted in any case."
  (is (equal '(:lisp-implementation nil t)
             (read-wire-string "(:lisp-implementation NIL T)"))))

(test wire-read-floats
  "Floats read as numbers, never as symbols."
  (is (= 1.5d0 (first (read-wire-string "(1.5)"))))
  (is (= 100d0 (first (read-wire-string "(1d2)"))))
  (is (= 1/2 (first (read-wire-string "(1/2)")))))

(test wire-read-dotted
  "A dotted pair reads as a cons."
  (is (equal '(1 . 2) (read-wire-string "(1 . 2)")))
  (is (equal '(1 2 . 3) (read-wire-string "(1 2 . 3)"))))

(test wire-read-string-escapes
  "Quotes and backslashes are unescaped."
  (is (string= "a\"b\\c"
               (read-wire-string "\"a\\\"b\\\\c\""))))

(test wire-read-foreign-symbol
  "A symbol that is not a keyword is kept as its printed name."
  (let ((form (first (read-wire-string "(slynk:connection-info)"))))
    (is (foreign-symbol-p form))
    (is (string= "slynk:connection-info" (foreign-symbol-name form)))))

(test wire-read-no-evaluation
  "Reader macros are not run and unknown packages are no problem."
  (is (foreign-symbol-p (read-wire-string "no-such-package:thing")))
  (is (wire-error-p (lambda ()
                      (read-wire-string "#.(error \"no\")")))))

(test wire-read-bad-text
  "Malformed text signals WIRE-ERROR."
  (dolist (text '("" "(" "(1 2" ")" "\"open" "(1 . 2 3)" "(. 1)" "1 2"))
    (is (wire-error-p (lambda () (read-wire-string text))))))

(test wire-write-request
  "A request prints in the syntax slynk reads."
  (is (string= "(:emacs-rex (slynk:ping 1) nil t 5)"
               (write-wire-string
                `(:emacs-rex (,(sym "slynk:ping") 1) nil t 5)))))

(test wire-write-string-escapes
  "Quotes and backslashes in strings are escaped."
  (is (string= "\"a\\\"b\\\\c\"" (write-wire-string "a\"b\\c"))))

(test wire-write-dotted
  "A dotted pair prints with a dot."
  (is (string= "(1 2 . 3)" (write-wire-string '(1 2 . 3)))))

(test wire-write-unwritable
  "Data with no wire form signals WIRE-ERROR."
  (is (wire-error-p (lambda () (write-wire-string 1.5))))
  (is (wire-error-p (lambda () (write-wire-string 'plain-symbol)))))

(test wire-round-trip
  "What is written reads back as the same data."
  (let ((form '(:emacs-rex (:a "x y" 3 nil t) "CL-USER" 12 (1 . 2))))
    (is (equal form (read-wire-string (write-wire-string form))))))

(test wire-packet-round-trip
  "A packet carries multibyte text with a byte count header."
  (let* ((text (format nil "(:write-string \"caf~c ~c\")"
                       (code-char #xe9) (code-char #x3bb)))
         (octets (with-output-to-sequence (out)
                   (write-packet out text))))
    (is (string= (format nil "~6,'0x" (length (wire-octets text)))
                 (map 'string #'code-char (subseq octets 0 6))))
    (is (string= text (read-packet (octets-stream octets))))))

(test wire-packet-crlf-default
  "A packet counts and carries a line feed as one octet where
flexi-streams defaults to CRLF, as on Windows."
  (let* ((flexi-streams:*default-eol-style* :crlf)
         (text (format nil "(:write-string \"a~%b\")"))
         (octets (with-output-to-sequence (out)
                   (write-packet out text))))
    (is (string= (format nil "~6,'0x" (length text))
                 (map 'string #'code-char (subseq octets 0 6))))
    (is (null (find 13 octets)))
    (is (string= text (read-packet (octets-stream octets))))))

(test wire-packet-header-case
  "The hexadecimal header may be upper or lower case."
  (let ((text (make-string 26 :initial-element #\a)))
    (is (string= text (read-packet
                       (octets-stream (packet-octets "00001a" text)))))
    (is (string= text (read-packet
                       (octets-stream (packet-octets "00001A" text)))))))

(test wire-packet-eof
  "An empty stream reads as :EOF."
  (is (eq :eof (read-packet (octets-stream #()))))
  (is (eq :eof (read-wire-message (octets-stream #())))))

(test wire-packet-bad
  "A bad header or a short body signals WIRE-ERROR."
  (is (wire-error-p (lambda ()
                      (read-packet (octets-stream
                                    (packet-octets "00000g" ""))))))
  (is (wire-error-p (lambda ()
                      (read-packet (octets-stream
                                    (packet-octets "000009" "abc")))))))

(test wire-message-round-trip
  "A message survives write-wire-message and read-wire-message."
  (let ((form '(:return (:ok ("out" "42")) 3))
        (octets nil))
    (setf octets (with-output-to-sequence (out)
                   (write-wire-message out form)))
    (is (equal form (read-wire-message (octets-stream octets))))))

(test parent-exit-is-the-end-of-input
  "Waiting returns once the input ends, whatever was written first."
  (is (null (wait-for-parent-exit (make-string-input-stream ""))))
  (is (null (wait-for-parent-exit (make-string-input-stream "abc")))))


;;; Reader

(defun kinds (nodes)
  "Return the kinds of NODES, in order."
  (mapcar #'node-kind nodes))

(defun spans (text nodes)
  "Return the source substring of each of NODES, in order."
  (mapcar (lambda (node)
            (subseq text (node-start node) (node-end node)))
          nodes))

(test reader-atoms
  "Each kind of atom is told apart and covers exactly its own text."
  (let* ((text "foo :kw \"s\" #\\a 12 'x #'f #(1 2) pkg:sym #:g")
         (nodes (scan text)))
    (is (equal '(:symbol :keyword :string :character :number
                 :quote :quote :vector :symbol :symbol)
               (kinds nodes)))
    (is (equal '("foo" ":kw" "\"s\"" "#\\a" "12" "'x" "#'f" "#(1 2)"
                 "pkg:sym" "#:g")
               (spans text nodes)))))

(test reader-nested-lists
  "A list carries its elements as children, nested lists included."
  (let* ((text "(defun foo (x) x)")
         (list (first (scan text))))
    (is (eq :list (node-kind list)))
    (is (= 0 (node-start list)))
    (is (= (length text) (node-end list)))
    (is (equal '(:symbol :symbol :list :symbol)
               (kinds (node-children list))))
    (is (equal '("(x)")
               (spans text (list (third (node-children list))))))))

(test reader-interns-nothing
  "Scanning a symbol of an unknown package neither fails nor interns."
  (let ((name "LOCUTUS-NO-SUCH-SYMBOL"))
    (multiple-value-bind (nodes problems)
        (scan (format nil "no-such-package:~a" name))
      (is (equal '(:symbol) (kinds nodes)))
      (is (null problems))
      (is (null (find-package "NO-SUCH-PACKAGE")))
      (is (null (find-symbol name :cl-user))))))

(test reader-comments
  "Line and block comments come back as skipped nodes."
  (let* ((text (format nil "; one~%#| two |# (x)"))
         (nodes (scan text)))
    (is (equal '(:skipped :skipped :list) (kinds nodes)))
    (is (equal (list (format nil "; one~%") "#| two |#" "(x)")
               (spans text nodes)))))

(test reader-features
  "The branch a feature expression rejects is a skipped node."
  (let* ((text "#+sbcl (yes) #-sbcl (no)")
         (nodes (scan text :features '(:sbcl))))
    (is (equal '(:dispatch :skipped) (kinds nodes)))
    (is (equal '("#+sbcl (yes)" "#-sbcl (no)") (spans text nodes))))
  (let ((nodes (scan "#+sbcl (yes) #-sbcl (no)" :features '(:ccl))))
    (is (equal '(:skipped :dispatch) (kinds nodes)))))

(test reader-feature-operators
  "AND, OR and NOT are evaluated against the given features."
  (let ((nodes (scan "#+(and sbcl (not win)) (a) #+(or ccl ecl) (b)"
                     :features '(:sbcl))))
    (is (equal '(:dispatch :skipped) (kinds nodes)))))

(test reader-skipped-detail
  "A skipped feature branch records why it was skipped."
  (let ((node (first (scan "#+nope (x)" :features '()))))
    (is (eq :skipped (node-kind node)))
    (is (equal '(:sharpsign-plus :nope)
               (let ((detail (node-detail node)))
                 (list (car detail)
                       (intern (string (cdr detail)) :keyword)))))))

(test reader-unterminated
  "An unterminated list ends at the end of the text and is reported."
  (let ((text "(defun foo (x) (+ x"))
    (multiple-value-bind (nodes problems) (scan text)
      (is (equal '(:list) (kinds nodes)))
      (is (= (length text) (node-end (first nodes))))
      (is (member :unterminated-list (mapcar #'problem-kind problems))))))

(test reader-unterminated-string
  "An unterminated string runs to the end of the text."
  (let ((text "(a \"open"))
    (multiple-value-bind (nodes problems) (scan text)
      (is (equal '(:list) (kinds nodes)))
      (is (= (length text) (node-end (first nodes))))
      (is (member :unterminated-string (mapcar #'problem-kind problems))))))

(test reader-stray-close
  "A stray close parenthesis is skipped and the next form still reads."
  (multiple-value-bind (nodes problems) (scan "(a) ) (b)")
    (is (equal '(:list :skipped :list) (kinds nodes)))
    (is (= 1 (length problems)))))

(test reader-no-read-eval
  "#. is a problem, never an evaluation."
  (multiple-value-bind (nodes problems) (scan "#.(error \"boom\") (ok)")
    (is (= 2 (length nodes)))
    (is (member :read-time-evaluation-inhibited
                (mapcar #'problem-kind problems)))))

(test reader-bad-dispatch
  "An unreadable dispatch does not stop the scan."
  (let ((nodes (scan "#<bad> (ok)")))
    (is (eq :list (node-kind (car (last nodes)))))))

(test reader-always-ends
  "Hostile fragments terminate and every range stays inside the text."
  (dolist (text '("" "(" ")" "\"" "#" "#\\" "|" "'" "`(a ,@" "#|" "(a . )"
                  "#+" "#+sbcl" "((((" "a:b:c" ":" "\\"))
    (let ((nodes (scan text)))
      (dolist (node nodes)
        (is (<= 0 (node-start node) (node-end node) (length text)))))))


;;; Tokens

(defun typed (text &rest keys)
  "Return the tokens of TEXT as a list of (type . source text)."
  (mapcar (lambda (token)
            (cons (token-type token)
                  (subseq text (token-start token) (token-end token))))
          (apply #'tokenize text keys)))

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


;;; Forms

(test forms-table
  "The table says what a form does, by name, with or without a package."
  (is (eq :definer (form-role (find-form "defun"))))
  (is (eq :function (form-kind (find-form "CL:DEFUN"))))
  (is (eq :recursive (form-shape (find-form "labels"))))
  (is (eq :type (form-kind (find-form "asdf:defsystem"))))
  (is (eq :class (form-shape (find-form "define-condition"))))
  (is (equal '(":initform" ":report" ":default-initargs")
             (form-code-keys (find-form "defclass"))))
  (is (equal '(":constructor")
             (form-lambda-keys (find-form "defstruct"))))
  (is (equal '(":include") (form-slot-keys (find-form "defstruct"))))
  (is (eq :definer (form-role (find-form "define-anything"))))
  (is (null (find-form "frobnicate"))))

(test forms-can-be-added
  "A form the table did not know is known once it is defined."
  (let ((name (format nil "locutus-~a" (random 1000000))))
    (is (null (find-form name)))
    (define-forms :binder (list name) :shape :let)
    (is (eq :let (form-shape (find-form name))))
    (is (equal (list (cons "special" name) '("localVariable" . "x")
                     '("localVariable" . "x"))
               (typed (format nil "(~a ((x y)) x)" name))))))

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


;;; Extension

(defun fake-environment (&rest pairs)
  "Return a function that looks up a variable in the plist PAIRS."
  (lambda (name)
    (getf pairs (intern name :keyword) nil)))

(test config-path-follows-the-platform
  "The config is in XDG_CONFIG_HOME, else the home directory, else
APPDATA on Windows; CLIDE_CONFIG names the file itself."
  (flet ((path (windows &rest pairs)
           (let ((found (config-path :getenv (apply #'fake-environment
                                                    pairs)
                                      :windows windows)))
             (and found (namestring found)))))
    (is (equal "/home/locutus/.config/vsclide/config.lisp"
               (path nil :home "/home/locutus")))
    (is (equal "/home/locutus/cfg/vsclide/config.lisp"
               (path nil :home "/home/locutus"
                         :xdg_config_home "/home/locutus/cfg")))
    (is (equal "C:/Users/locutus/vsclide/config.lisp"
               (path t :appdata "C:/Users/locutus")))
    (is (equal "/tmp/locutus.lisp"
               (path nil :clide_config "/tmp/locutus.lisp"
                         :home "/home/locutus")))
    (is (null (path nil)))
    (is (null (config-directory :getenv (fake-environment)
                                :windows t)))))


;;; Commands

(defvar *ran* '()
  "What the methods the tests add to a command have done.")

(defun eval-in-user (text)
  "Evaluate the form in TEXT in the package of the user's config."
  (let ((*package* (find-package :clide-user)))
    (eval (read-from-string text))))

(test define-command-registers-a-command
  "A command is found by its lower case name, its description is the
string before the body, and the body runs with the connection."
  (eval-in-user "(define-command locutus-hello (ide)
                   \"Say hello.\"
                   (list ide \"hello\"))")
  (eval-in-user "(define-command locutus-bare () 7)")
  (let ((hello (find-command "locutus-hello"))
        (bare (find-command "locutus-bare")))
    (is (equal "Say hello." (command-description hello)))
    (is (equal '(:connection "hello") (run-command hello :connection)))
    (is (null (command-description bare)))
    (is (eql 7 (run-command bare nil)))
    (is (null (find-command "locutus-missing")))))

(test a-string-alone-is-the-value-not-the-description
  "A body of one string is what the command returns."
  (eval-in-user "(define-command locutus-text () \"just text\")")
  (let ((command (find-command "locutus-text")))
    (is (null (command-description command)))
    (is (equal "just text" (run-command command nil)))))

(test commands-are-listed-in-order-and-replaced
  "The list is in the order of the names, and defining a name again
replaces the command."
  (eval-in-user "(define-command locutus-b () 1)")
  (eval-in-user "(define-command locutus-a () 1)")
  (eval-in-user "(define-command locutus-b () 2)")
  (let ((names (loop :for command :in (list-commands)
                     :for name := (princ-to-string command)
                     :when (search "LOCUTUS-" (string-upcase name))
                       :collect (subseq name (1+ (position #\Space name))
                                        (1- (length name))))))
    (is (equal '("locutus-a" "locutus-b")
               (remove-if-not (lambda (name)
                                (member name '("locutus-a" "locutus-b")
                                        :test #'string=))
                              names))))
  (is (eql 2 (run-command (find-command "locutus-b") nil))))

(test a-command-takes-methods
  "A user can write methods on RUN-COMMAND for a command."
  (setf *ran* '())
  (eval-in-user "(define-command locutus-wrapped () 7)")
  (eval-in-user "(defmethod run-command :after
                     ((command locutus-wrapped) ide)
                   (declare (ignore ide))
                   (push :after clide/tests/lib::*ran*))")
  (is (eql 7 (run-command (find-command "locutus-wrapped") nil)))
  (is (equal '(:after) *ran*)))


;;; Calls into VS Code

(defvar *asked* '()
  "The calls the stub of the tests has been given, last first, each a
list of the method, its params as an alist and the seconds to wait.")

(defmacro with-editor ((result) &body body)
  "Run BODY with every call to VS Code recorded in *ASKED* and answered
with RESULT, a form evaluated for each call."
  `(let ((*asked* '())
         (*requester*
           (lambda (method params seconds)
             (push (list method
                         (loop :for key :being :the :hash-keys :of params
                                 :using (hash-value value)
                               :collect (cons key value))
                         seconds)
                   *asked*)
             ,result)))
     ,@body))

(defun asked-params (method)
  "Return the params of the last call to METHOD, as an alist."
  (second (find method *asked* :key #'first :test #'string=)))

(test the-messages-and-edits-name-their-calls
  "Each function asks for its method, with the text it was given."
  (with-editor ('null)
    (show-message "hi" :level :error)
    (insert-text "a")
    (replace-selection "b")
    (replace-text "c")
    (is (equal '("ui/message" "editor/insert" "editor/replaceSelection"
                 "editor/replaceAll")
               (reverse (mapcar #'first *asked*))))
    (is (equal "error" (cdr (assoc "level" (asked-params "ui/message")
                                   :test #'string=))))
    (is (equal "b" (cdr (assoc "text"
                               (asked-params "editor/replaceSelection")
                               :test #'string=))))))

(test a-question-answers-with-nil-when-cancelled
  "NIL for a cancelled input or choice, and for a no or no answer."
  (with-editor ('null)
    (is (null (ask-input "Name?" :default "x")))
    (is (null (ask-choice "Pick" '(:a :b))))
    (is (null (ask-confirm "Sure?")))
    (is (equal "x" (cdr (assoc "default" (asked-params "ui/input")
                               :test #'string=))))))

(test a-choice-returns-the-item-not-its-text
  "The items go as the text they print, and the index comes back as the
item."
  (with-editor (1)
    (is (eq :b (ask-choice "Pick" '(:a :b :c))))
    (is (equalp #("A" "B" "C")
                (cdr (assoc "items" (asked-params "ui/choice")
                            :test #'string=)))))
  (with-editor (7)
    (is (null (ask-choice "Pick" '(:a :b))))))

(test a-question-waits-long-and-a-message-does-not
  "A question waits for the user for minutes, a message for seconds."
  (with-editor ("x")
    (ask-input "Name?")
    (show-message "hi")
    (is (< 60 (third (find "ui/input" *asked* :key #'first
                                              :test #'string=))))
    (is (> 60 (third (find "ui/message" *asked* :key #'first
                                                :test #'string=))))))

(test ask-confirm-is-true-only-for-yes
  "True is yes; false and anything else is not."
  (with-editor (t) (is (eq t (ask-confirm "Sure?"))))
  (with-editor (nil) (is (null (ask-confirm "Sure?")))))

(test the-editor-fields-are-strings-or-nil
  "Reading the editor gives a string, or NIL when no editor is open."
  (with-editor ("text")
    (is (equal "text" (editor-file)))
    (is (equal "text" (editor-selection)))
    (is (equal "text" (editor-text)))
    (is (equal '("path" "selection" "text")
               (reverse (mapcar (lambda (call)
                                  (cdr (assoc "field" (second call)
                                              :test #'string=)))
                                *asked*)))))
  (with-editor ('null)
    (is (null (editor-file)))
    (is (null (editor-text)))))

(test a-timeout-cancels-a-question-and-fails-a-message
  "A question not answered in time is cancelled; a message that cannot
be delivered signals."
  (let ((*requester* (lambda (method params seconds)
                       (declare (ignore method params seconds))
                       (error 'vscode-timeout :message "late"))))
    (is (null (ask-input "Name?")))
    (signals vscode-timeout (show-message "hi"))))

(test without-an-editor-the-functions-signal
  "With nothing connected, and for what is not a string, an error."
  (let ((*requester* nil))
    (signals vscode-error (show-message "hi"))
    (signals vscode-error (editor-text)))
  (with-editor ('null)
    (signals type-error (insert-text 42))
    (signals type-error (ask-input 7))))


;;; Indentation

(test define-indentation-sets-a-rule-by-lower-case-name
  "The name is lower case and without a package prefix, the spec is not
evaluated, and defining a name again replaces the rule."
  (eval-in-user "(define-indentation Locutus-With (4 &body))")
  (is (equal '(4 &body) (find-indentation "locutus-with")))
  (is (equal '(4 &body) (find-indentation "cl-user:locutus-with")))
  (eval-in-user "(define-indentation locutus-with (no-such-function 1))")
  (is (equal '(clide-user::no-such-function 1)
             (find-indentation "LOCUTUS-WITH"))))

(test indentation-rules-are-listed-in-order
  "The list holds (NAME . SPEC) in the order of the names."
  (register-indentation "locutus-b" 1)
  (register-indentation "locutus-a" nil)
  (let ((mine (remove-if-not (lambda (entry)
                               (member (car entry)
                                       '("locutus-a" "locutus-b")
                                       :test #'string=))
                             (list-indentations))))
    (is (equal '(("locutus-a") ("locutus-b" . 1)) mine))))

(test an-indentation-spec-must-be-a-spec
  "A spec that is neither atoms nor a proper list of them is refused,
and refused rules are not kept."
  (signals error (register-indentation "locutus-bad" (cons 1 2)))
  (signals error (register-indentation "locutus-bad" (list (make-hash-table))))
  (is (null (find-indentation "locutus-bad"))))


;;; Hooks

(defun hook-names (hooks names)
  "Return the names of HOOKS that are among NAMES, in the order of HOOKS."
  (remove-if-not (lambda (name) (member name names :test #'string=))
                 (mapcar #'hook-name hooks)))

(test define-hook-registers-a-hook
  "A hook is found by its lower case name, its description is the string
before the body, and its function takes the event."
  (eval-in-user "(define-hook locutus-on-save save-event (event)
                   \"Note saves.\"
                   (event-path event))")
  (let ((hook (find-hook "locutus-on-save")))
    (is (equal "Note saves." (hook-description hook)))
    (is (equal "/x.lisp"
               (funcall (hook-function hook)
                        (make-instance 'save-event :path "/x.lisp"))))
    (is (null (find-hook "locutus-missing")))))

(defun forget-hook (name)
  "Remove the hook NAME from the table of hooks."
  (setf clide/lib/hooks::*hooks*
        (remove name clide/lib/hooks::*hooks*
                :key #'hook-name :test #'string=)))

(test hooks-want-their-events-and-the-subclasses
  "A hook sees the events of its class and of its subclasses only, and
one on a class that is not known is passed over.  The unknown class is
named by one hook only for this test, with the warnings it brings thrown
away, and its summary made here."
  (eval-in-user "(define-hook locutus-any event () 1)")
  (eval-in-user "(define-hook locutus-connect connect-event () 2)")
  (eval-in-user "(define-hook locutus-unknown no-such-class-here () 3)")
  (let ((names '("locutus-any" "locutus-connect" "locutus-unknown"))
        (*error-output* (make-broadcast-stream)))
    (unwind-protect
         (with-compilation-unit (:override t)
           (is (equal '("locutus-any" "locutus-connect")
                      (hook-names (hooks-for (make-instance 'connect-event))
                                  names)))
           (is (equal '("locutus-any")
                      (hook-names (hooks-for (make-instance 'save-event
                                                            :path "/x"))
                                  names))))
      (forget-hook "locutus-unknown"))))

(test defining-a-hook-again-replaces-it-in-place
  "A name defined again keeps its place in the order."
  (eval-in-user "(define-hook locutus-first event () 1)")
  (eval-in-user "(define-hook locutus-second event () 2)")
  (eval-in-user "(define-hook locutus-first event () 3)")
  (let ((event (make-instance 'connect-event)))
    (is (equal '("locutus-first" "locutus-second")
               (hook-names (hooks-for event)
                           '("locutus-first" "locutus-second"))))
    (is (eql 3 (funcall (hook-function (find-hook "locutus-first"))
                        event)))))
