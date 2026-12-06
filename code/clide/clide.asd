(defsystem "clide"
  :description "Lisp side of VSCLIDE: slynk bridge and JSON-RPC server."
  :author "Erik P Almaraz"
  :license "MIT"
  :version (:read-file-form "version.sexp" :at (0 1))
  :depends-on ("bordeaux-threads"
               "cl-ppcre"
               "trivial-gray-streams"
               "flexi-streams"
               "usocket"
               "com.inuoe.jzon"
               "eclector")
  :components
  ((:module "base"
    :pathname "base"
    :components ((:file "ansi-color")
                 (:file "jsonrpc")
                 (:file "slynk-wire")
                 (:file "server"       :depends-on ("jsonrpc"))
                 (:file "slynk-client" :depends-on ("slynk-wire"))
                 (:file "hub"          :depends-on ("jsonrpc"
                                                    "slynk-wire"
                                                    "slynk-client"
                                                    "server"))
                 (:file "location"     :depends-on ("hub"))
                 (:file "compiler"     :depends-on ("hub"
                                                    "location"))
                 (:file "inspector"    :depends-on ("hub"))
                 (:file "stickers"     :depends-on ("hub"
                                                    "compiler"
                                                    "inspector"))
                 (:file "debugger"     :depends-on ("hub"
                                                    "location"
                                                    "stickers"))
                 (:file "language"     :depends-on ("hub"
                                                    "location"))
                 (:file "indentation"  :depends-on ("hub"))))
   (:module "sexp"
    :pathname "sexp"
    :depends-on ("base")
    :components ((:file "node")
                 (:file "dialect")
                 (:file "forms")
                 (:file "tokens"   :depends-on ("node"
                                                "dialect"
                                                "forms"))
                 (:file "paredit"  :depends-on ("node"
                                                "dialect"))
                 (:file "document" :depends-on ("node"
                                                "dialect"
                                                "tokens"
                                                "paredit"))))
   (:module "reader"
    :pathname "reader"
    :depends-on ("base" "sexp")
    :components ((:file "reader")
                 (:file "lexicon")
                 (:file "forms"       :depends-on ("lexicon"))
                 (:file "common-lisp" :depends-on ("reader"
                                                   "lexicon"
                                                   "forms"))))
   (:module "scheme"
    :pathname "scheme"
    :depends-on ("base" "sexp")
    :components ((:file "reader")
                 (:file "lexicon")
                 (:file "forms")
                 (:file "scheme" :depends-on ("reader"
                                              "lexicon"
                                              "forms"))))
   (:module "elisp"
    :pathname "elisp"
    :depends-on ("base" "sexp")
    :components ((:file "reader")
                 (:file "lexicon")
                 (:file "forms")
                 (:file "elisp" :depends-on ("reader"
                                             "lexicon"
                                             "forms"))))
   (:module "templates"
    :pathname "templates"
    :depends-on ("base")
    :components ((:file "license")
                 (:file "context"     :depends-on ("license"))
                 (:file "template"    :depends-on ("context"))
                 (:file "common-lisp" :depends-on ("context"
                                                   "template"))))
   (:module "extension"
    :pathname "extension"
    :depends-on ("base" "reader" "templates")
    :components ((:file "commands")
                 (:file "hooks")
                 (:file "indentation")
                 (:file "vscode")
                 (:file "user"            :depends-on ("commands"
                                                       "hooks"
                                                       "indentation"
                                                       "vscode"))
                 (:file "template-commands" :depends-on ("commands"
                                                         "vscode"))
                 (:file "config"          :depends-on ("user"
                                                       "template-commands"))
                 (:file "command-methods" :depends-on ("commands"
                                                       "user"))
                 (:file "hook-runner"     :depends-on ("hooks"
                                                       "user"))))
   (:module "interface"
    :pathname "./"
    :depends-on ("base" "sexp" "reader" "scheme" "elisp" "extension")
    :components ((:file "parent")
                 (:file "startup")
                 (:file "ide")
                 (:file "events")
                 (:file "clide" :depends-on ("parent"
                                             "startup"
                                             "ide"
                                             "events")))))
  :in-order-to ((test-op (test-op "clide/tests")))
  :build-operation "program-op"
  :build-pathname "../../out/clide"
  :entry-point "clide:main"
  :long-description "
clide is the Common Lisp side of VSCLIDE, a Common Lisp IDE for VS Code.
It speaks slynk to a running Lisp and serves the extension over JSON-RPC
on a loopback socket.")


;;; Subsystems

(defsystem "clide/tests"
  :description "Unit Tests."
  :depends-on ("clide" "fiveam" "slynk")
  :components
  ((:module "tests"
    :components
    ((:file "suite")
     (:module "harness"
      :depends-on ("suite")
      :components ((:file "unit")
                   (:file "server")
                   (:file "slynk")
                   (:file "project")))
     (:module "base"
      :depends-on ("suite" "harness")
      :components ((:file "jsonrpc")
                   (:file "slynk-wire")
                   (:file "server")
                   (:file "server-calls")
                   (:file "slynk-client")
                   (:file "debugger")
                   (:file "inspector")
                   (:file "language")
                   (:file "compiler")
                   (:file "stickers")))
     (:module "sexp"
      :depends-on ("suite" "harness")
      :components ((:file "dialect")
                   (:file "forms")
                   (:file "tokens")
                   (:file "paredit")
                   (:file "document")))
     (:module "reader"
      :depends-on ("suite" "harness")
      :components ((:file "reader")
                   (:file "forms")))
     (:module "scheme"
      :depends-on ("suite" "harness")
      :components ((:file "reader")
                   (:file "tokens")
                   (:file "paredit")
                   (:file "document")))
     (:module "elisp"
      :depends-on ("suite" "harness")
      :components ((:file "reader")
                   (:file "tokens")
                   (:file "paredit")
                   (:file "document")))
     (:module "templates"
      :depends-on ("suite" "harness")
      :components ((:file "license")
                   (:file "context")
                   (:file "common-lisp")))
     (:module "extension"
      :depends-on ("suite" "harness")
      :components ((:file "user")
                   (:file "commands")
                   (:file "command-methods")
                   (:file "config")
                   (:file "hooks")
                   (:file "hook-runner")
                   (:file "indentation")
                   (:file "vscode")
                   (:file "template-commands")))
     (:file "parent"    :depends-on ("suite"))
     (:file "ide"       :depends-on ("suite" "harness"))
     (:file "repl"      :depends-on ("suite" "harness"))
     (:file "ide-hooks" :depends-on ("suite" "harness")))))
  :perform (test-op (o c)
             (unwind-protect
                  (symbol-call :fiveam :run!
                               (find-symbol "SUITE" :clide/tests/suite))
               (symbol-call :clide/tests/harness/slynk :shutdown-slynk))))
